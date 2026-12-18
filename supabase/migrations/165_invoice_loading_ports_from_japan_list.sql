-- 165: the invoice form's "Port of loading" list also shows the active ports of Japan > Ports & shippers (jp_lists, kind 'port').
-- Before: only the loading ports typed on the Company page (invoice_setup) were offered, so a port added on Ports & shippers (OSAKA) never appeared.
-- The Company page ports stay first and in their order (the first one is still the default); the Ports & shippers ones follow.
-- "Port of discharge" is unchanged (the Company page list).
-- money_get is replaced from the live version (same as file 93); only the 'loading_ports' line is new.

create or replace function public.money_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; s jsonb; car_ jsonb;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id;
  if o.id is null then raise exception 'Order not found'; end if;
  select data into s from public.invoice_setup where id;
  if o.kind = 'dealer' then car_ := public.money_inv_car(o.id); end if;
  return jsonb_build_object('order', to_jsonb(o) - 'inv_frozen', 'calc', public.money_calc(o.id), 'today', public.money_today(),
    'settings', (select to_jsonb(s2) - 'id' from public.money_settings s2 where id),
    'charges', coalesce((select jsonb_agg(jsonb_build_object('label', label, 'amount', amount) order by sort, id) from public.money_charges where order_id = o.id), '[]'),
    'payments', coalesce((select jsonb_agg(to_jsonb(p) order by p.paid_on desc, p.created_at desc) from public.money_payments p where p.order_id = o.id), '[]'),
    'docs', coalesce((select jsonb_agg(to_jsonb(d) order by d.created_at) from public.money_docs d where d.order_id = o.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('detail', detail, 'by', by_name, 'at', at) order by id desc) from public.money_events where order_id = o.id), '[]'),
    'deposit_pct', case when o.ap_id is null then o.dep_agreed else (select deposit_pct from public.dealer_money where ap_id = o.ap_id) end,
    'rating', case when o.kind = 'dealer' and o.ap_id is not null then public.money_rating(o.ap_id) end,
    'dealer_status', (select status from public.profiles where id = o.ap_id),
    'invoice', case when o.kind = 'dealer' then jsonb_build_object('car', car_,
      'buyer', public.money_inv_buyer(o.id),
      'loading_ports', coalesce((select jsonb_agg(x order by o2) from (
          select x, min(o2) o2 from (
            select btrim(v.t) x, v.n o2 from jsonb_array_elements_text(coalesce(s -> 'loading_ports', '[]'::jsonb)) with ordinality v(t, n)
            union all
            select name, 1000 + row_number() over (order by name) from public.jp_lists where kind = 'port' and active
          ) q where coalesce(x, '') <> '' group by x) q2), '[]'::jsonb),
      'discharge_ports', s -> 'discharge_ports',
      'company_ok', coalesce(s ->> 'company_name', '') <> '' and coalesce(s ->> 'bank_account', '') <> '',
      'next_no', case when o.invoice_no is null then public.money_inv_number(coalesce(o.invoiced_on, public.money_today()), false) end,
      'same_chassis', coalesce((select jsonb_agg(x.no || ' ' || x.party_name order by x.no) from public.money_orders x
          where x.id <> o.id and x.kind = 'dealer' and x.status in ('open', 'completed') and coalesce(car_ ->> 'chassis', '') <> ''
            and upper(coalesce(x.inv ->> 'chassis', (select l.chassis_no from public.lots l where l.id = x.lot_id), '')) = car_ ->> 'chassis'), '[]')) end);
end $$;

notify pgrst, 'reload schema';

-- check: should list YOKOHAMA, JAPAN first (Company page) then OSAKA, JAPAN (Ports & shippers), once each
select x from (select btrim(v.t) x, v.n o2 from jsonb_array_elements_text(coalesce((select data -> 'loading_ports' from public.invoice_setup where id), '[]'::jsonb)) with ordinality v(t, n)
  union all select name, 1000 + row_number() over (order by name) from public.jp_lists where kind = 'port' and active) q group by x order by min(o2);
