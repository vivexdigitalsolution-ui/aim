-- 81: company name at the top of dealer invoices.   Run in the Japan Auction project > SQL Editor, after 80. Safe to run again.
--   An admin types it in Orders & money > Money settings. Dealers get it with their own invoices.

alter table public.money_settings add column if not exists invoice_from text;

create or replace function public.money_settings_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  update public.money_settings set
    cust_dep_mode      = coalesce(p ->> 'cust_dep_mode', cust_dep_mode),
    cust_dep_value     = coalesce((p ->> 'cust_dep_value')::numeric, cust_dep_value),
    booking_default    = coalesce((p ->> 'booking_default')::numeric, booking_default),
    dealer_dep_days    = coalesce((p ->> 'dealer_dep_days')::int, dealer_dep_days),
    balance_before_eta = coalesce((p ->> 'balance_before_eta')::int, balance_before_eta),
    near_days          = coalesce((p ->> 'near_days')::int, near_days),
    normal_extra_jpy   = coalesce((p ->> 'normal_extra_jpy')::numeric, normal_extra_jpy),
    jp_account         = case when p ? 'jp_account' then nullif(btrim(p ->> 'jp_account'), '') else jp_account end,
    my_account         = case when p ? 'my_account' then nullif(btrim(p ->> 'my_account'), '') else my_account end,
    invoice_from       = case when p ? 'invoice_from' then nullif(btrim(p ->> 'invoice_from'), '') else invoice_from end,
    updated_at = now(), updated_name = public.money_who()
  where id;
  if exists (select 1 from public.money_settings where id and cust_dep_mode = 'percent' and cust_dep_value > 100) then raise exception 'A percentage cannot be above 100'; end if;
end $$;

-- as in 80, plus invoice_from, and each order's party_name and dep_value (both printed on the invoice)
create or replace function public.my_money() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if not (public.is_active_ap() and public.session_ok()) then raise exception 'Sign in as a dealer'; end if;
  return jsonb_build_object('today', public.money_today(), 'account', (select jp_account from public.money_settings where id),
    'invoice_from', (select invoice_from from public.money_settings where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'car', o.car, 'currency', o.currency, 'status', o.status, 'invoiced_on', o.invoiced_on,
        'party_name', o.party_name, 'dep_value', o.dep_value,
        'deposit_due', o.deposit_due, 'balance_due', o.balance_due, 'eta', o.eta, 'vessel', o.vessel, 'bl_no', o.bl_no,
        'calc', public.money_calc(o.id) - 'refund_due',
        'charges', coalesce((select jsonb_agg(jsonb_build_object('label', label, 'amount', amount) order by sort, id) from public.money_charges where order_id = o.id), '[]'),
        'payments', coalesce((select jsonb_agg(jsonb_build_object('kind', p.kind, 'amount', p.amount, 'paid_on', p.paid_on, 'status', p.status, 'receipt_no', p.receipt_no,
            'sent_myr', p.sent_myr, 'reason', case when p.status = 'void' then p.void_reason end, 'confirmed_at', p.confirmed_at) order by p.paid_on desc, p.created_at desc)
          from public.money_payments p where p.order_id = o.id and (p.status <> 'void' or p.source = 'dealer')), '[]'),
        'docs', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'path', path) order by created_at) from public.money_docs where order_id = o.id and dealer_visible), '[]')
      ) order by (o.status = 'open') desc, o.created_at desc)
      from public.money_orders o where o.ap_id = me and o.kind = 'dealer' and (o.invoiced_on is not null)), '[]'));
end $$;
