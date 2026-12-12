-- 145: Payables views: the purchase invoices of one car (for the link on Car progress), money by car, a payee's own page, and the Finance overview screen.
-- Read only. Run after 144. Safe to run twice.
insert into public.role_access_default (role, screen, allowed) values ('manager','finance',true), ('staff','finance',false), ('accounts','finance',true), ('japan','finance',false) on conflict (role, screen) do nothing;
insert into public.role_access (role, screen, allowed) values ('manager','finance',true), ('staff','finance',false), ('accounts','finance',true), ('japan','finance',false) on conflict (role, screen) do nothing;

create or replace function public.pay_car_invoices(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'payee', y.name, 'total', i.total_jpy, 'due_date', i.due_date,
      'cleared', (select cleared from public.pay_inv_paid(i.id)), 'floating', (select floating from public.pay_inv_paid(i.id)),
      'car_total', (select sum(l.amount_jpy + l.tax_jpy) from public.pay_invoice_lines l where l.invoice_id = i.id and l.file_id = p_file)) order by i.invoice_date desc)
    from public.pay_invoices i join public.pay_payees y on y.id = i.payee_id
   where i.status = 'open' and exists (select 1 from public.pay_invoice_lines l where l.invoice_id = i.id and l.file_id = p_file)), '[]'::jsonb);
end $$;

-- money by car: what each car cost us on invoices, what is paid, what is left
create or replace function public.pay_by_car() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(z order by z ->> 'no' desc) from (
    select jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'invoiced', sum(cl.share), 'owed', sum(cl.share * (i.total_jpy - pd.cleared - pd.floating) / nullif(i.total_jpy, 0)),
      'floating', sum(cl.share * pd.floating / nullif(i.total_jpy, 0)),
      'invoices', jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'payee', y.name, 'due_date', i.due_date, 'car_total', cl.share,
         'paid', i.total_jpy - pd.cleared - pd.floating <= 0) order by i.due_date nulls last)) as z
      from (select l.file_id, l.invoice_id, sum(l.amount_jpy + l.tax_jpy) as share from public.pay_invoice_lines l where l.file_id is not null group by l.file_id, l.invoice_id) cl
      join public.pay_invoices i on i.id = cl.invoice_id and i.status = 'open' join public.pay_payees y on y.id = i.payee_id join public.car_files c on c.id = cl.file_id
      cross join lateral public.pay_inv_paid(i.id) pd group by c.id) s), '[]'::jsonb);
end $$;

-- one payee: the details, every invoice and every payment
create or replace function public.pay_payee_page(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.money_need_staff();
  select jsonb_build_object('id', y.id, 'name', y.name, 'kind', y.kind, 'member_no', y.member_no, 'invoiced_by', y.invoiced_by, 'term_kind', y.term_kind, 'term_days', y.term_days, 'note', y.note,
    'banks', coalesce((select jsonb_agg(jsonb_build_object('purpose', b.purpose, 'bank_name', b.bank_name, 'branch', b.branch, 'account_no', b.account_no, 'account_name', b.account_name) order by b.purpose) from public.pay_banks b where b.payee_id = y.id and b.active), '[]'::jsonb),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'venue', v.name, 'invoice_date', i.invoice_date, 'due_date', i.due_date, 'total', i.total_jpy, 'status', i.status,
        'cleared', pd.cleared, 'floating', pd.floating, 'owed', i.total_jpy - pd.cleared - pd.floating,
        'late_days', case when i.status = 'open' and i.due_date < current_date and i.total_jpy - pd.cleared - pd.floating > 0 then current_date - i.due_date else 0 end,
        'cars', (select string_agg(distinct c.no || ' ' || concat_ws(' ', c.brand, c.model), ' · ') from public.pay_invoice_lines l join public.car_files c on c.id = l.file_id where l.invoice_id = i.id)) order by i.invoice_date desc)
        from public.pay_invoices i left join public.pay_venues v on v.id = i.venue_id cross join lateral public.pay_inv_paid(i.id) pd where i.payee_id = y.id and i.status = 'open'), '[]'::jsonb),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'paid_on', p.paid_on, 'amount', p.amount_jpy, 'fee', p.fee_jpy, 'reference', p.reference, 'slip_path', p.slip_path, 'status', p.status, 'cleared_on', p.cleared_on,
        'invoices', (select string_agg(coalesce(i.invoice_no, i.no), ', ') from public.pay_payment_lines l join public.pay_invoices i on i.id = l.invoice_id where l.payment_id = p.id)) order by p.paid_on desc)
        from public.pay_payments p where p.payee_id = y.id and p.status <> 'void'), '[]'::jsonb))
    into r from public.pay_payees y where y.id = p_id;
  return r;
end $$;

revoke all on function public.pay_car_invoices(uuid), public.pay_by_car(), public.pay_payee_page(uuid) from public, anon;
grant execute on function public.pay_car_invoices(uuid), public.pay_by_car(), public.pay_payee_page(uuid) to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.pay_payee_page(uuid)') is not null as views_ready;
