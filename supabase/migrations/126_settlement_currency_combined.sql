-- 126: settlement, more detail and combined payments.
--  * a countries table (Malaysia only for now) pointing at the existing currencies table (MYR). Each AP holder has a country; the country gives the currency the dealer pays in.
--  * what the dealer actually sent: the amount in their currency (optional). The currency itself comes from the dealer's country, not typed per invoice.
--  * one transfer can pay several invoices of the same dealer (late payment combined with another invoice): one slip, one reference,
--    one payment line per invoice, tied together by transfer_group. Accounts clear the whole transfer in one go.
-- Replaces the functions from 125 (written by me, so no live copy to compare). Run after 125. Safe to run twice.

-- public.currencies already exists (the calculator uses it, MYR is in it): it is used as it is, never changed here.
create table if not exists public.countries (code text primary key check (code ~ '^[A-Z]{2}$'), name text not null, currency_code text not null references public.currencies(code));
insert into public.countries (code, name, currency_code) values ('MY', 'Malaysia', 'MYR') on conflict (code) do nothing;
alter table public.countries enable row level security;
drop policy if exists countries_read on public.countries; create policy countries_read on public.countries for select to authenticated using (true);
revoke all on public.countries from anon;
revoke insert, update, delete on public.countries from authenticated;
alter table public.profiles add column if not exists country_code text references public.countries(code);
update public.profiles set country_code = 'MY' where role = 'ap_holder' and country_code is null;

-- staff set the country of an AP holder
create or replace function public.ap_country_set(p_ap uuid, p_country text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if p_country is not null and not exists (select 1 from public.countries where code = p_country) then raise exception 'Unknown country'; end if;
  update public.profiles set country_code = p_country where id = p_ap and role = 'ap_holder';
end $$;

-- the currency a dealer pays in (MYR when no country is set)
create or replace function public.ap_currency(p_ap uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select c.currency_code from public.profiles p join public.countries c on c.code = p.country_code where p.id = p_ap), 'MYR') $$;

alter table public.money_payments add column if not exists sent_currency text;
alter table public.money_payments add column if not exists sent_amount numeric check (sent_amount >= 0);
alter table public.money_payments add column if not exists transfer_group uuid;
create index if not exists money_payments_group_idx on public.money_payments (transfer_group) where transfer_group is not null;
-- the old RM-only figure becomes the new pair
update public.money_payments set sent_currency = 'MYR', sent_amount = sent_myr where sent_myr is not null and sent_amount is null;

-- staff: the dealer sent money. p: kind, amount, transfer_on, slip_path (required), bank_ref, note, payment_id (a slip the dealer sent in),
--   sent_amount (in the dealer's currency, optional), and also = [{order_id, kind, amount}] for other invoices of the same dealer paid by the same transfer
create or replace function public.settlement_record(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; o2 public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
  cur_ text; sent_ numeric := (nullif(p ->> 'sent_amount', ''))::numeric;
  note_ text := nullif(btrim(p ->> 'note'), ''); grp uuid; x jsonb; xk text; xa numeric; names text := '';
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount the dealer sent'; end if;
  if kind_ is null or kind_ not in ('booking', 'deposit', 'balance', 'other') then raise exception 'Choose what the money is for'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the dealer transferred (not in the future)'; end if;
  cur_ := public.ap_currency(o.ap_id);
  if sent_ is not null and sent_ <= 0 then sent_ := null; end if;
  if ref_ is not null and exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id is distinct from (nullif(p ->> 'payment_id', ''))::uuid) then
    raise exception 'This bank reference is already used'; end if;
  if jsonb_typeof(p -> 'also') = 'array' and jsonb_array_length(p -> 'also') > 0 then grp := gen_random_uuid(); end if;

  if nullif(p ->> 'payment_id', '') is not null then
    select * into pay from public.money_payments where id = (p ->> 'payment_id')::uuid and order_id = o.id;
    if pay.id is null or pay.status <> 'waiting' then raise exception 'That slip is not waiting any more'; end if;
    if coalesce(slip_, pay.slip_path) is null then raise exception 'Keep the dealer''s slip with the payment'; end if;
    update public.money_payments set kind = kind_, amount = amt, paid_on = day_, transfer_on = day_, bank_ref = coalesce(ref_, bank_ref), note = coalesce(note_, note),
      slip_path = coalesce(slip_, slip_path), status = 'recorded', recorded_name = public.money_who(),
      sent_currency = cur_, sent_amount = sent_, transfer_group = grp where id = pay.id;
    id_ := pay.id; slip_ := coalesce(slip_, pay.slip_path);
  else
    if slip_ is null then raise exception 'Keep the dealer''s slip with the payment (PDF or picture)'; end if;
    insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group)
    values (o.id, kind_, amt, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp) returning id into id_;
  end if;
  perform public.money_log(o.id, 'Dealer transfer recorded: ' || kind_ || ' ' || public.money_fmt(o.currency, amt) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' (floating until Accounts confirm it cleared)');

  if grp is not null then
    for x in select * from jsonb_array_elements(p -> 'also') loop
      xa := (nullif(x ->> 'amount', ''))::numeric; xk := coalesce(nullif(x ->> 'kind', ''), 'balance');
      if coalesce(xa, 0) <= 0 then continue; end if;
      if xk not in ('booking', 'deposit', 'balance', 'other') then raise exception 'Choose what the money is for'; end if;
      select * into o2 from public.money_orders where id = (x ->> 'order_id')::uuid for update;
      if o2.id is null or o2.id = o.id then raise exception 'Choose another invoice of the same dealer'; end if;
      if o2.kind <> 'dealer' or o2.status <> 'open' then raise exception 'Invoice % cannot take a payment', o2.no; end if;
      if not ((o.ap_id is not null and o2.ap_id = o.ap_id) or (o.ap_id is null and o2.party_name = o.party_name)) then raise exception 'Invoice % belongs to another dealer', o2.no; end if;
      insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group)
      values (o2.id, xk, xa, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp);
      names := names || case when names = '' then '' else ', ' end || o2.no;
      perform public.money_log(o2.id, 'Dealer transfer recorded: ' || xk || ' ' || public.money_fmt(o2.currency, xa) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' together with ' || o.no || ' (floating until Accounts confirm it cleared)');
    end loop;
    perform public.money_log(o.id, 'The same transfer also pays: ' || names);
  end if;
  return id_;
end $$;

-- Accounts: the money reached our Japan account. For a combined transfer, the amount that arrived is the total of all its invoices:
-- if it is less, every invoice gets its share (the rest stays outstanding); if it is more, the extra goes on the invoice opened.
create or replace function public.settlement_clear(p_payment uuid, p_cleared_on date, p_amount numeric, p_bank_ref text) returns text
language plpgsql security definer set search_path = public as $$
declare pay public.money_payments; r public.money_payments; o public.money_orders; rn text; rns text := ''; ref_ text := nullif(btrim(p_bank_ref), '');
  tot numeric; left_ numeric; n int; i int := 0; amt numeric;
begin
  perform public.money_need_clearer();
  select * into pay from public.money_payments where id = p_payment for update;
  if pay.id is null or pay.status <> 'recorded' then raise exception 'Only a recorded transfer can be confirmed as cleared'; end if;
  if p_cleared_on is null or p_cleared_on > public.money_today() then raise exception 'Enter the date on the bank statement (not in the future)'; end if;
  if p_cleared_on < coalesce(pay.transfer_on, pay.paid_on) then raise exception 'The money cannot clear before the dealer sent it'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'Enter the amount that arrived'; end if;
  if ref_ is null then raise exception 'Enter the bank reference from the statement'; end if;
  if exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed')
             and id <> pay.id and transfer_group is distinct from pay.transfer_group) then raise exception 'This bank reference is already used'; end if;
  select coalesce(sum(amount), 0), count(*) into tot, n from public.money_payments
   where status = 'recorded' and (id = pay.id or (pay.transfer_group is not null and transfer_group = pay.transfer_group));
  left_ := p_amount;
  for r in select * from public.money_payments where status = 'recorded' and (id = pay.id or (pay.transfer_group is not null and transfer_group = pay.transfer_group))
           order by (id = pay.id) desc, created_at, id for update loop
    i := i + 1;
    select * into o from public.money_orders where id = r.order_id for update;
    if n = 1 then amt := p_amount;
    elsif p_amount >= tot then amt := r.amount + case when i = 1 then p_amount - tot else 0 end;
    elsif i = n then amt := greatest(left_, 0);
    else amt := round(p_amount * r.amount / tot, 2); end if;
    left_ := left_ - amt;
    if amt <= 0 then amt := 0.01; end if;
    rn := 'R-' || lpad(nextval('public.money_receipt_seq')::text, 6, '0');
    rns := rns || case when rns = '' then '' else ', ' end || rn;
    update public.money_payments set status = 'confirmed', amount = amt, bank_ref = ref_, paid_on = p_cleared_on, cleared_on = p_cleared_on,
      receipt_no = rn, confirmed_at = now(), confirmed_name = public.money_who() where id = r.id;
    perform public.money_log(o.id, 'Cleared in the Japan account on ' || to_char(p_cleared_on, 'DD Mon YYYY') || ': ' || r.kind || ' ' || public.money_fmt(o.currency, amt)
      || case when amt < r.amount then ' (sent ' || public.money_fmt(o.currency, r.amount) || ', ' || public.money_fmt(o.currency, r.amount - amt) || ' short)' else '' end || ', receipt ' || rn
      || case when n > 1 then ' (one transfer paying ' || n || ' invoices)' else '' end);
    perform public.money_tell_dealer(o.id, 'money', 'Payment received: ' || public.money_fmt(o.currency, amt), 'Order ' || o.no || ', receipt ' || rn);
  end loop;
  return rns;
end $$;

-- the settlement page: now with ap_id so a transfer can be combined with the dealer's other invoices
create or replace function public.settlement_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('today', public.money_today(), 'orders', coalesce((select jsonb_agg(x order by x.next_due nulls last, x.no) from (
    select m.id, m.no, m.invoice_no, m.party_name, m.ap_id, m.car, m.currency, m.deposit_due, m.balance_due,
           least(m.deposit_due, m.balance_due) as next_due,
           (k.c ->> 'total')::numeric as total, (k.c ->> 'net')::numeric as received, (k.c ->> 'waiting')::numeric as floating, (k.c ->> 'waiting_n')::int as floating_n,
           (k.c ->> 'outstanding')::numeric as outstanding, (k.c ->> 'deposit_left')::numeric as deposit_left, (k.c ->> 'late_days')::int as late_days
      from public.money_orders m cross join lateral (select public.money_calc(m.id) as c) k
     where m.kind = 'dealer' and m.status = 'open' and m.invoiced_on is not null and (k.c ->> 'outstanding')::numeric > 0) x), '[]'));
end $$;

-- extra detail of the payments of one order (money_get is left alone): currency, bank, and the other invoices paid by the same transfer
create or replace function public.settlement_payments(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('currency', public.ap_currency((select ap_id from public.money_orders where id = p_order)), 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'sent_currency', p.sent_currency, 'sent_amount', p.sent_amount,
      'transfer_group', p.transfer_group,
      'with', coalesce((select jsonb_agg(jsonb_build_object('order_id', q.order_id, 'no', m2.no, 'kind', q.kind, 'amount', q.amount, 'status', q.status) order by m2.no)
                          from public.money_payments q join public.money_orders m2 on m2.id = q.order_id
                         where p.transfer_group is not null and q.transfer_group = p.transfer_group and q.id <> p.id), '[]'::jsonb)))
    from public.money_payments p where p.order_id = p_order), '[]'::jsonb));
end $$;

-- the clearing page: one card per transfer (a combined transfer is one card listing its invoices)
create or replace function public.clearing_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return jsonb_build_object('today', public.money_today(),
    'queue', coalesce((select jsonb_agg(z order by z.transfer_on, z.created_at) from (
        select jsonb_build_object('id', f.id, 'order_id', f.order_id, 'no', f.no, 'invoice_no', f.invoice_no, 'party', f.party_name, 'car', f.car, 'currency', f.currency,
          'kind', f.kind, 'amount', g.total, 'transfer_on', f.transfer_on, 'bank_ref', f.bank_ref, 'slip_path', f.slip_path, 'note', f.note, 'by', f.recorded_name,
          'sent_currency', f.sent_currency, 'sent_amount', f.sent_amount, 'sent_myr', f.sent_myr,
          'parts', g.parts) as z, f.transfer_on, f.created_at
        from (
          select p.*, m.no, m.invoice_no, m.party_name, m.car, m.currency, row_number() over (partition by coalesce(p.transfer_group, p.id) order by p.created_at, p.id) as rn
            from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'recorded' and p.kind <> 'refund') f
        cross join lateral (
          select sum(q.amount) as total, jsonb_agg(jsonb_build_object('order_id', q.order_id, 'no', m3.no, 'kind', q.kind, 'amount', q.amount) order by q.created_at, q.id) as parts
            from public.money_payments q join public.money_orders m3 on m3.id = q.order_id
           where q.status = 'recorded' and (q.id = f.id or (f.transfer_group is not null and q.transfer_group = f.transfer_group))) g
        where f.rn = 1) w), '[]'),
    'done', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'no', m.no, 'party', m.party_name, 'currency', m.currency, 'kind', p.kind, 'amount', p.amount,
        'transfer_on', p.transfer_on, 'cleared_on', p.cleared_on, 'receipt_no', p.receipt_no, 'bank_ref', p.bank_ref, 'slip_path', p.slip_path) order by p.cleared_on desc, p.confirmed_at desc)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'confirmed' and p.kind <> 'refund' and p.cleared_on >= public.money_today() - 30), '[]'));
end $$;

do $$ declare f text;
begin
  foreach f in array array['settlement_record(uuid,jsonb)', 'settlement_clear(uuid,date,numeric,text)', 'settlement_list()', 'settlement_payments(uuid)', 'clearing_list()', 'ap_country_set(uuid,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- check: 3 new columns, 7 functions (expect 3, 7)
select (select count(*) from information_schema.columns where table_name = 'money_payments' and column_name in ('sent_currency', 'sent_amount', 'transfer_group')) as new_columns,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('settlement_record', 'settlement_clear', 'settlement_list', 'settlement_payments', 'clearing_list', 'ap_country_set', 'ap_currency')) as functions;
