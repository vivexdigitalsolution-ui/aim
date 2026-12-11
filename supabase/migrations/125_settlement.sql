-- 125: settlement of dealer invoices.
-- A dealer payment now has two dates: transfer_on (the dealer sent it, from their slip) and cleared_on (it reached our Japan account, confirmed by Accounts).
-- Between the two it is "floating". The proof (the dealer's PDF or picture) is stored with the payment.
--  * settlement_record  : staff record a dealer transfer with its slip (status 'recorded' = floating)
--  * settlement_clear   : Accounts (or an admin) confirm the money cleared, with the bank statement date, the amount that arrived and the reference
--  * settlement_list / clearing_list : the two pages; jp_cash also returns the floating amounts for the cash flow
-- jp_cash below is the live version (read from the database on 2026-12-11) plus the floating list.
-- Run after 124. Safe to run twice.

alter table public.money_payments add column if not exists transfer_on date;
alter table public.money_payments add column if not exists cleared_on date;
update public.money_payments set transfer_on = paid_on where transfer_on is null;
update public.money_payments set cleared_on = paid_on where status = 'confirmed' and cleared_on is null;

-- every way a payment is made keeps both dates in step: the first date is the transfer, a confirmed payment has a cleared date
create or replace function public.money_payment_dates() returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then new.transfer_on := coalesce(new.transfer_on, new.paid_on); end if;
  if new.status = 'confirmed' and new.cleared_on is null then new.cleared_on := new.paid_on; end if;
  return new;
end $$;
drop trigger if exists money_payment_dates on public.money_payments;
create trigger money_payment_dates before insert or update on public.money_payments for each row execute function public.money_payment_dates();

-- who may say that money has cleared: Accounts and admins
create or replace function public.money_need_clearer() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if public.is_admin() then return; end if;
  if exists (select 1 from public.profiles where id = auth.uid() and role = 'accounts' and status = 'active') and not public.area_blocked(array['clearing']) then return; end if;
  raise exception 'Only Accounts or an admin can confirm that money has cleared';
end $$;

-- the two new screens (admin always can)
insert into public.role_access_default (role, screen, allowed) values
  ('manager','settlement',true), ('staff','settlement',true), ('accounts','settlement',true), ('japan','settlement',false),
  ('manager','clearing',true), ('staff','clearing',false), ('accounts','clearing',true), ('japan','clearing',false)
on conflict (role, screen) do nothing;
insert into public.role_access (role, screen, allowed) values
  ('manager','settlement',true), ('staff','settlement',true), ('accounts','settlement',true), ('japan','settlement',false),
  ('manager','clearing',true), ('staff','clearing',false), ('accounts','clearing',true), ('japan','clearing',false)
on conflict (role, screen) do nothing;

-- staff: the dealer sent money. p: kind, amount, transfer_on, slip_path (required), bank_ref, note, sent_myr, payment_id (a slip the dealer sent in)
create or replace function public.settlement_record(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount the dealer sent'; end if;
  if kind_ is null or kind_ not in ('booking', 'deposit', 'balance', 'other') then raise exception 'Choose what the money is for'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the dealer transferred (not in the future)'; end if;
  if ref_ is not null and exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id is distinct from (nullif(p ->> 'payment_id', ''))::uuid) then
    raise exception 'This bank reference is already used'; end if;
  if nullif(p ->> 'payment_id', '') is not null then
    select * into pay from public.money_payments where id = (p ->> 'payment_id')::uuid and order_id = o.id;
    if pay.id is null or pay.status <> 'waiting' then raise exception 'That slip is not waiting any more'; end if;
    if coalesce(slip_, pay.slip_path) is null then raise exception 'Keep the dealer''s slip with the payment'; end if;
    update public.money_payments set kind = kind_, amount = amt, paid_on = day_, transfer_on = day_, bank_ref = coalesce(ref_, bank_ref), note = coalesce(nullif(btrim(p ->> 'note'), ''), note),
      slip_path = coalesce(slip_, slip_path), status = 'recorded', recorded_name = public.money_who() where id = pay.id;
    id_ := pay.id;
  else
    if slip_ is null then raise exception 'Keep the dealer''s slip with the payment (PDF or picture)'; end if;
    insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, sent_myr, note, slip_path, recorded_name)
    values (o.id, kind_, amt, day_, day_, ref_, (nullif(p ->> 'sent_myr', ''))::numeric, nullif(btrim(p ->> 'note'), ''), slip_, public.money_who())
    returning id into id_;
  end if;
  perform public.money_log(o.id, 'Dealer transfer recorded: ' || kind_ || ' ' || public.money_fmt(o.currency, amt) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' (floating until Accounts confirm it cleared)');
  return id_;
end $$;

-- Accounts: the money reached our Japan account. The amount that arrived may be less (bank charges): the rest stays outstanding.
create or replace function public.settlement_clear(p_payment uuid, p_cleared_on date, p_amount numeric, p_bank_ref text) returns text
language plpgsql security definer set search_path = public as $$
declare pay public.money_payments; o public.money_orders; rn text; ref_ text := nullif(btrim(p_bank_ref), '');
begin
  perform public.money_need_clearer();
  select * into pay from public.money_payments where id = p_payment for update;
  if pay.id is null or pay.status <> 'recorded' then raise exception 'Only a recorded transfer can be confirmed as cleared'; end if;
  select * into o from public.money_orders where id = pay.order_id for update;
  if p_cleared_on is null or p_cleared_on > public.money_today() then raise exception 'Enter the date on the bank statement (not in the future)'; end if;
  if p_cleared_on < coalesce(pay.transfer_on, pay.paid_on) then raise exception 'The money cannot clear before the dealer sent it'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'Enter the amount that arrived'; end if;
  if ref_ is null then raise exception 'Enter the bank reference from the statement'; end if;
  if exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id <> pay.id) then raise exception 'This bank reference is already used'; end if;
  rn := 'R-' || lpad(nextval('public.money_receipt_seq')::text, 6, '0');
  update public.money_payments set status = 'confirmed', amount = p_amount, bank_ref = ref_, paid_on = p_cleared_on, cleared_on = p_cleared_on,
    receipt_no = rn, confirmed_at = now(), confirmed_name = public.money_who() where id = pay.id;
  perform public.money_log(o.id, 'Cleared in the Japan account on ' || to_char(p_cleared_on, 'DD Mon YYYY') || ': ' || pay.kind || ' ' || public.money_fmt(o.currency, p_amount)
    || case when p_amount < pay.amount then ' (sent ' || public.money_fmt(o.currency, pay.amount) || ', ' || public.money_fmt(o.currency, pay.amount - p_amount) || ' short)' else '' end || ', receipt ' || rn);
  perform public.money_tell_dealer(o.id, 'money', 'Payment received: ' || public.money_fmt(o.currency, p_amount), 'Order ' || o.no || ', receipt ' || rn);
  return rn;
end $$;

-- the settlement page: dealer invoices that are issued and not fully paid, with what is floating
create or replace function public.settlement_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('today', public.money_today(), 'orders', coalesce((select jsonb_agg(x order by x.next_due nulls last, x.no) from (
    select m.id, m.no, m.invoice_no, m.party_name, m.car, m.currency, m.deposit_due, m.balance_due,
           least(m.deposit_due, m.balance_due) as next_due,
           (k.c ->> 'total')::numeric as total, (k.c ->> 'net')::numeric as received, (k.c ->> 'waiting')::numeric as floating, (k.c ->> 'waiting_n')::int as floating_n,
           (k.c ->> 'outstanding')::numeric as outstanding, (k.c ->> 'deposit_left')::numeric as deposit_left, (k.c ->> 'late_days')::int as late_days
      from public.money_orders m cross join lateral (select public.money_calc(m.id) as c) k
     where m.kind = 'dealer' and m.status = 'open' and m.invoiced_on is not null and (k.c ->> 'outstanding')::numeric > 0) x), '[]'));
end $$;

-- the clearing page: transfers waiting to be confirmed, and what was confirmed in the last 30 days
create or replace function public.clearing_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return jsonb_build_object('today', public.money_today(),
    'queue', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'no', m.no, 'invoice_no', m.invoice_no, 'party', m.party_name, 'car', m.car, 'currency', m.currency,
        'kind', p.kind, 'amount', p.amount, 'transfer_on', coalesce(p.transfer_on, p.paid_on), 'bank_ref', p.bank_ref, 'sent_myr', p.sent_myr, 'slip_path', p.slip_path, 'note', p.note, 'by', p.recorded_name) order by coalesce(p.transfer_on, p.paid_on), p.created_at)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'recorded' and p.kind <> 'refund'), '[]'),
    'done', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'no', m.no, 'party', m.party_name, 'currency', m.currency, 'kind', p.kind, 'amount', p.amount,
        'transfer_on', p.transfer_on, 'cleared_on', p.cleared_on, 'receipt_no', p.receipt_no, 'bank_ref', p.bank_ref, 'slip_path', p.slip_path) order by p.cleared_on desc, p.confirmed_at desc)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'confirmed' and p.kind <> 'refund' and p.cleared_on >= public.money_today() - 30), '[]'));
end $$;

-- cash flow: as live, plus the floating amounts (a dealer sent the money, it has not cleared yet)
create or replace function public.jp_cash() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare today date := (now() at time zone 'Asia/Tokyo')::date; since date;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  since := today - 7;
  return jsonb_build_object('today', today, 'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.due nulls last, x.file_no, x.what) from (
    -- the winning price we owe the auction
    select 'car'::text as kind, f.id as id, 'out'::text as dir, f.id as file_id, f.no as file_no, concat_ws(' ', f.brand, f.model) as car,
           'car'::text as what, null::text as item_key, f.auction_house as party, f.won_price_jpy as amount, f.auction_due as due, f.auction_paid_on as paid_on, false as estimate, null::uuid as order_id
      from public.car_files f where f.result = 'won' and f.won_price_jpy > 0 and (f.auction_paid_on is null or f.auction_paid_on >= since)
    union all
    select 'cost', c.id, 'out', f.id, f.no, concat_ws(' ', f.brand, f.model), c.label, c.item_key, c.party, c.amount_jpy, c.due_on, c.paid_on, c.status = 'estimate', null
      from public.order_costs c join public.car_files f on f.id = c.file_id where c.amount_jpy > 0 and (c.paid_on is null or c.paid_on >= since)
    union all
    -- money that should come back
    select 'refund', c.id, 'in', f.id, f.no, concat_ws(' ', f.brand, f.model), c.label, c.item_key, c.party, c.refundable_jpy, c.refund_expected, c.refund_received, false, null
      from public.order_costs c join public.car_files f on f.id = c.file_id
     where c.refundable_jpy > 0 and (c.refund_status = 'waiting' or (c.refund_status = 'returned' and c.refund_received >= since))
    union all
    -- what dealers owe on issued invoices
    select 'dealer', m.id, 'in', f.id, f.no, m.car, d.what, null, m.party_name, d.amount, d.due, null, false, m.id
      from public.money_orders m
      left join public.car_files f on f.id = m.file_id or (m.bid_id is not null and f.bid_id = m.bid_id)
      cross join lateral (select public.money_calc(m.id) as c) k
      cross join lateral (values ('deposit', (k.c ->> 'deposit_left')::numeric, m.deposit_due),
                                 ('balance', (k.c ->> 'outstanding')::numeric - (k.c ->> 'deposit_left')::numeric, m.balance_due)) as d(what, amount, due)
     where m.kind = 'dealer' and m.currency = 'JPY' and m.status = 'open' and m.invoiced_on is not null and d.amount > 0
    union all
    select 'received', p.id, 'in', f.id, f.no, m.car, p.kind, null, m.party_name, p.amount, null, p.paid_on, false, m.id
      from public.money_payments p join public.money_orders m on m.id = p.order_id
      left join public.car_files f on f.id = m.file_id or (m.bid_id is not null and f.bid_id = m.bid_id)
     where m.kind = 'dealer' and m.currency = 'JPY' and p.status = 'confirmed' and p.kind <> 'refund' and p.paid_on >= since
  ) x), '[]'),
  -- floating: sent by the dealer, not cleared in our account yet (still inside "coming in" above, which counts confirmed money only)
  'floating', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'file_id', f.id, 'file_no', f.no, 'car', m.car, 'party', m.party_name, 'what', p.kind,
        'amount', p.amount, 'transfer_on', coalesce(p.transfer_on, p.paid_on), 'checked', p.status = 'recorded') order by coalesce(p.transfer_on, p.paid_on))
      from public.money_payments p join public.money_orders m on m.id = p.order_id
      left join public.car_files f on f.id = m.file_id or (m.bid_id is not null and f.bid_id = m.bid_id)
     where m.kind = 'dealer' and m.currency = 'JPY' and p.status in ('waiting', 'recorded') and p.kind <> 'refund'), '[]'));
end $$;

do $$ declare f text;
begin
  foreach f in array array['settlement_record(uuid,jsonb)', 'settlement_clear(uuid,date,numeric,text)', 'settlement_list()', 'clearing_list()', 'jp_cash()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- check: 2 new columns, 4 new functions, 2 new screens per role set (expect 2, 4, 8)
select (select count(*) from information_schema.columns where table_name = 'money_payments' and column_name in ('transfer_on', 'cleared_on')) as new_columns,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('settlement_record', 'settlement_clear', 'settlement_list', 'clearing_list')) as new_functions,
       (select count(*) from public.role_access where screen in ('settlement', 'clearing')) as access_rows;
