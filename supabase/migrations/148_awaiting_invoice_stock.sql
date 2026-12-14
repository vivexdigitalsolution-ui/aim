-- 148: company stock cars also need a supplier's purchase invoice, so they are listed under "Awaiting invoice" too
--      (pay_list left out source = 'stock'). The car name now includes the grade, on that list, By car and the car picker.
-- Each function is the live version with only those changes.

create or replace function public.pay_list() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
begin
  perform public.money_need_staff();
  return jsonb_build_object(
    'payees', coalesce((select jsonb_agg(x order by x ->> 'name') from (select jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind, 'term_kind', p.term_kind, 'term_days', p.term_days,
        'invoiced', sum(i.total_jpy), 'owed', sum(i.total_jpy - pd.cleared - pd.floating), 'floating', sum(pd.floating),
        'invoices', jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'venue', v.name, 'invoice_date', i.invoice_date, 'due_date', i.due_date, 'total', i.total_jpy,
          'owed', i.total_jpy - pd.cleared - pd.floating, 'floating', pd.floating, 'cleared', pd.cleared,
          'late_days', case when i.due_date is not null and i.due_date < current_date and i.total_jpy - pd.cleared - pd.floating > 0 then current_date - i.due_date else 0 end,
          'cars', (select string_agg(distinct c.no || ' ' || concat_ws(' ', c.brand, c.model), ' · ') from public.pay_invoice_lines l join public.car_files c on c.id = l.file_id where l.invoice_id = i.id)) order by i.due_date nulls last, i.invoice_date desc)) as x
      from public.pay_payees p join public.pay_invoices i on i.payee_id = p.id and i.status = 'open' left join public.pay_venues v on v.id = i.venue_id
      cross join lateral public.pay_inv_paid(i.id) pd where p.active group by p.id) s), '[]'::jsonb),
    'awaiting', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model, c.grade), 'chassis', c.chassis_no, 'house', c.auction_house, 'lot_no', c.lot_no, 'sale_date', c.auction_date, 'won_price', c.won_price_jpy) order by c.auction_date desc nulls last)
      from public.car_files c where c.result = 'won' and c.closed_at is null and not exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id and l.kind = 'car_price')), '[]'::jsonb));
end $function$;

create or replace function public.pay_by_car() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(z order by z ->> 'no' desc) from (
    select jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model, c.grade), 'chassis', c.chassis_no, 'invoiced', sum(cl.share), 'owed', sum(cl.share * (i.total_jpy - pd.cleared - pd.floating) / nullif(i.total_jpy, 0)),
      'floating', sum(cl.share * pd.floating / nullif(i.total_jpy, 0)),
      'invoices', jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'payee', y.name, 'due_date', i.due_date, 'car_total', cl.share,
         'paid', i.total_jpy - pd.cleared - pd.floating <= 0) order by i.due_date nulls last)) as z
      from (select l.file_id, l.invoice_id, sum(l.amount_jpy + l.tax_jpy) as share from public.pay_invoice_lines l where l.file_id is not null group by l.file_id, l.invoice_id) cl
      join public.pay_invoices i on i.id = cl.invoice_id and i.status = 'open' join public.pay_payees y on y.id = i.payee_id join public.car_files c on c.id = cl.file_id
      cross join lateral public.pay_inv_paid(i.id) pd group by c.id) s), '[]'::jsonb);
end $function$;

create or replace function public.pay_pick_cars() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model, c.grade), 'chassis', c.chassis_no, 'house', c.auction_house, 'lot_no', c.lot_no, 'sale_date', c.auction_date, 'won_price', c.won_price_jpy,
      'has_price_line', exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id and l.kind = 'car_price')) order by c.auction_date desc nulls last, c.no desc)
    from public.car_files c where c.result = 'won' and c.closed_at is null), '[]'::jsonb);
end $function$;

notify pgrst, 'reload schema';
