-- 80: order money and shipment (phase 4).   Run in the Japan Auction project > SQL Editor. Safe to run again.
--   Dealer orders (JPY, paid to the Japan account) and walk-in customer orders (RM, cash or loan).
--   Staff record money, an admin confirms it. Only confirmed money counts. Records are never deleted, only voided with a reason.
--   Dealers read their own orders through my_money(); they never read the tables.

-- ── 1. Settings ──
create table if not exists public.money_settings (
  id                  boolean primary key default true check (id),
  cust_dep_mode       text    not null default 'amount' check (cust_dep_mode in ('amount', 'percent')),
  cust_dep_value      numeric not null default 15000 check (cust_dep_value >= 0),     -- RM, or % of the car body price
  booking_default     numeric not null default 500 check (booking_default >= 0),
  dealer_dep_days     int     not null default 7 check (dealer_dep_days between 0 and 90),   -- after the invoice
  balance_before_eta  int     not null default 7 check (balance_before_eta between 0 and 90),
  near_days           int     not null default 7 check (near_days between 1 and 30),
  normal_extra_jpy    numeric not null default 50000 check (normal_extra_jpy >= 0),   -- Free dealers pay the CIF table fee plus this
  jp_account          text,                                                           -- shown to dealers
  my_account          text,                                                           -- for customer receipts
  updated_at          timestamptz not null default now(),
  updated_name        text
);
insert into public.money_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.dealer_money (
  ap_id        uuid primary key references public.profiles(id) on delete cascade,
  deposit_pct  numeric not null check (deposit_pct between 20 and 50),
  updated_at   timestamptz not null default now(),
  updated_name text
);

-- ── 2. Orders, invoice lines, payments, documents, history ──
create sequence if not exists public.money_order_seq;
create sequence if not exists public.money_receipt_seq;

create table if not exists public.money_orders (
  id             uuid primary key default gen_random_uuid(),
  no             text not null unique,
  kind           text not null check (kind in ('dealer', 'customer')),
  currency       text not null check (currency in ('JPY', 'MYR')),
  bid_id         uuid unique references public.bids(id) on delete set null,
  ap_id          uuid references public.profiles(id) on delete set null,
  party_name     text not null,
  party_phone    text,
  party_email    text,
  car            text not null,
  lot_id         uuid,
  pay_type       text check (pay_type in ('cash', 'loan')),
  body_price     numeric check (body_price >= 0),
  total_price    numeric check (total_price >= 0),                    -- customer on-the-road price; a dealer total is the sum of the charges
  dep_mode       text check (dep_mode in ('amount', 'percent')),
  dep_value      numeric check (dep_value >= 0),
  booking_amount numeric check (booking_amount >= 0),
  invoiced_on    date,
  deposit_due    date,
  balance_due    date,
  eta            date,
  vessel         text,
  bl_no          text,
  loan_bank      text,
  loan_amount    numeric check (loan_amount >= 0),
  loan_status    text not null default 'none' check (loan_status in ('none', 'submitted', 'approved', 'rejected')),
  lou_date       date,
  unit_agreed_on date,
  bought_on      date,
  arrived_on     date,
  delivered_on   date,
  status         text not null default 'open' check (status in ('open', 'completed', 'cancelled', 'resold')),
  closed_reason  text,
  loss_amount    numeric check (loss_amount >= 0),
  refundable     boolean,
  closed_on      date,
  note           text,                                                -- staff only
  created_at     timestamptz not null default now(),
  created_name   text
);
create index if not exists money_orders_ap_idx on public.money_orders (ap_id);
create index if not exists money_orders_open_idx on public.money_orders (status) where status = 'open';

create table if not exists public.money_charges (
  id       bigint generated always as identity primary key,
  order_id uuid not null references public.money_orders(id) on delete cascade,
  label    text not null,
  amount   numeric not null check (amount <> 0),
  sort     int not null default 0
);
create index if not exists money_charges_order_idx on public.money_charges (order_id);

create table if not exists public.money_payments (
  id             uuid primary key default gen_random_uuid(),
  order_id       uuid not null references public.money_orders(id) on delete restrict,
  kind           text not null check (kind in ('booking', 'deposit', 'balance', 'other', 'refund')),
  amount         numeric not null check (amount > 0),                 -- what arrived, in the order's currency
  paid_on        date not null,
  bank_ref       text,
  sent_myr       numeric check (sent_myr >= 0),                       -- dealer: the RM they sent, for information
  note           text,
  source         text not null default 'staff' check (source in ('staff', 'dealer')),
  status         text not null default 'recorded' check (status in ('waiting', 'recorded', 'confirmed', 'void')),
  slip_path      text,
  receipt_no     text unique,
  created_at     timestamptz not null default now(),
  recorded_name  text,
  confirmed_at   timestamptz,
  confirmed_name text,
  void_reason    text,
  void_name      text,
  voided_at      timestamptz
);
create index if not exists money_payments_order_idx on public.money_payments (order_id);
create unique index if not exists money_payments_ref_uq on public.money_payments (upper(btrim(bank_ref))) where status in ('recorded', 'confirmed') and btrim(coalesce(bank_ref, '')) <> '';

create table if not exists public.money_docs (
  id             uuid primary key default gen_random_uuid(),
  order_id       uuid not null references public.money_orders(id) on delete cascade,
  name           text not null,
  path           text not null unique,
  dealer_visible boolean not null default false,
  created_at     timestamptz not null default now(),
  created_name   text
);
create index if not exists money_docs_order_idx on public.money_docs (order_id);

create table if not exists public.money_events (
  id       bigint generated always as identity primary key,
  order_id uuid not null references public.money_orders(id) on delete cascade,
  detail   text not null,
  by_name  text,
  at       timestamptz not null default now()
);
create index if not exists money_events_order_idx on public.money_events (order_id);

alter table public.money_settings enable row level security;
alter table public.dealer_money   enable row level security;
alter table public.money_orders   enable row level security;
alter table public.money_charges  enable row level security;
alter table public.money_payments enable row level security;
alter table public.money_docs     enable row level security;
alter table public.money_events   enable row level security;
do $$
declare t text;
begin
  foreach t in array array['money_settings', 'dealer_money', 'money_orders', 'money_charges', 'money_payments', 'money_docs', 'money_events'] loop
    execute format('drop policy if exists %I on public.%I', t || '_staff', t);
    execute format('create policy %I on public.%I for select to authenticated using ((select public.is_staff()))', t || '_staff', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

-- ── 3. Small helpers (not callable from a browser) ──
create or replace function public.money_today() returns date language sql stable as $$ select (now() at time zone 'Asia/Kuala_Lumpur')::date $$;

create or replace function public.money_who() returns text language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(nullif(contact_name, ''), nullif(company_name, ''), email) from public.profiles where id = auth.uid()), 'system') $$;

create or replace function public.money_need_staff() returns void language plpgsql stable security definer set search_path = public as $$
begin if not public.is_staff() then raise exception 'Staff only'; end if; end $$;

create or replace function public.money_need_admin() returns void language plpgsql stable security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'Only an admin can do this'; end if; end $$;

create or replace function public.money_log(p_order uuid, p_detail text) returns void language sql security definer set search_path = public as $$
  insert into public.money_events (order_id, detail, by_name) values (p_order, p_detail, public.money_who()) $$;

create or replace function public.money_fmt(p_cur text, p numeric) returns text language sql immutable as $$
  select case when p_cur = 'JPY' then '¥' else 'RM' end || regexp_replace(to_char(coalesce(p, 0), 'FM999,999,999,990.00'), '\.00$', '') $$;

create or replace function public.money_tell_dealer(p_order uuid, p_kind text, p_title text, p_body text, p_dedupe text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; n int;
begin
  select * into o from public.money_orders where id = p_order;
  if o.ap_id is null then return false; end if;
  insert into public.notifications (user_id, kind, title, body, link, dedupe) values (o.ap_id, p_kind, p_title, p_body, '/payments', p_dedupe)
    on conflict (user_id, dedupe) do nothing;
  get diagnostics n = row_count;
  return n > 0;
end $$;

create or replace function public.money_tell_staff(p_order uuid, p_kind text, p_title text, p_body text, p_dedupe text default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
    select p.id, p_kind, p_title, p_body, '/money/' || p_order, p_dedupe from public.profiles p where p.role in ('admin', 'staff') and p.status = 'active'
    on conflict (user_id, dedupe) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ── 4. The money position of one order (the one place it is worked out) ──
create or replace function public.money_calc(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  o public.money_orders; s public.money_settings; today date := public.money_today();
  total numeric; paid numeric; refunded numeric; net numeric; waiting numeric; waiting_n int;
  dep numeric := 0; dep_left numeric := 0; book_left numeric := 0; out_ numeric := 0;
  next_what text; next_amount numeric; next_due date; late int := 0; stage text; refund_due numeric := 0; dep_open boolean;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null then return null; end if;
  select * into s from public.money_settings where id;
  if o.kind = 'dealer' then select coalesce(sum(amount), 0) into total from public.money_charges where order_id = o.id;
  else total := coalesce(o.total_price, 0); end if;
  select coalesce(sum(amount) filter (where status = 'confirmed' and kind <> 'refund'), 0),
         coalesce(sum(amount) filter (where status = 'confirmed' and kind = 'refund'), 0),
         coalesce(sum(amount) filter (where status in ('waiting', 'recorded')), 0),
         count(*) filter (where status in ('waiting', 'recorded'))
    into paid, refunded, waiting, waiting_n from public.money_payments where order_id = o.id;
  net := paid - refunded;
  if o.dep_mode = 'amount' then dep := coalesce(o.dep_value, 0);
  elsif o.dep_mode = 'percent' then dep := round(coalesce(case when o.kind = 'dealer' then total else o.body_price end, 0) * coalesce(o.dep_value, 0) / 100, case when o.currency = 'JPY' then 0 else 2 end); end if;
  if total > 0 then dep := least(dep, total); end if;
  out_ := greatest(total - net, 0);
  dep_left := greatest(dep - net, 0);

  if o.status = 'open' then
    -- a deposit is asked for: a dealer after the invoice; a loan customer only once the loan is approved
    dep_open := case when o.kind = 'dealer' then o.invoiced_on is not null when o.pay_type = 'loan' then o.loan_status = 'approved' else true end;
    if o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status in ('none', 'submitted') then
      book_left := greatest(coalesce(o.booking_amount, 0) - net, 0);
      if book_left > 0 then next_what := 'booking'; next_amount := book_left; next_due := o.deposit_due; end if;
    elsif o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then null;
    elsif dep_open and dep_left > 0 then next_what := 'deposit'; next_amount := dep_left; next_due := o.deposit_due;
    elsif dep_open and out_ > 0 then next_what := 'balance'; next_amount := out_; next_due := o.balance_due;
    end if;
    if next_what is not null and next_due < today then late := today - next_due; end if;
    if dep_open and out_ > 0 and o.balance_due < today then late := greatest(late, today - o.balance_due); end if;
  end if;

  if (o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected') or (o.status = 'cancelled' and o.refundable) then refund_due := greatest(net, 0); end if;

  stage := case
    when o.status = 'completed' then 'Completed'
    when o.status = 'cancelled' then 'Cancelled'
    when o.status = 'resold' then 'Refused by dealer, resold'
    when o.kind = 'dealer' and o.invoiced_on is null then 'Invoice to issue'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then 'Loan rejected'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'none' then case when book_left > 0 then 'Waiting for booking' else 'Booking received, submit the loan' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'submitted' then 'Loan submitted'
    when dep_left > 0 then case when o.kind = 'dealer' then 'Waiting for deposit' else 'Collect deposit' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.unit_agreed_on is null and o.bought_on is null then 'Agree the unit'
    when o.kind = 'customer' and o.bought_on is null then 'Deposit paid, buy the car'
    when o.arrived_on is not null and out_ > 0 then case when o.pay_type = 'loan' then 'Arrived, waiting for the bank' else 'Arrived, collect balance' end
    when o.arrived_on is not null and o.delivered_on is null then 'Arrived, to deliver'
    when o.delivered_on is not null then case when out_ > 0 then 'Delivered, money outstanding' else 'Delivered' end
    when o.vessel is not null or o.bl_no is not null then case when out_ > 0 then 'Shipped, waiting for balance' else 'Shipped' end
    when out_ > 0 then 'Waiting for balance'
    else 'Fully paid' end;

  return jsonb_build_object('total', total, 'paid', paid, 'refunded', refunded, 'net', net, 'waiting', waiting, 'waiting_n', waiting_n,
    'deposit', dep, 'deposit_left', dep_left, 'outstanding', case when o.status = 'open' then out_ else 0 end,
    'next_what', next_what, 'next_amount', next_amount, 'next_due', next_due, 'late_days', late,
    'near', next_due is not null and next_due >= today and next_due - today <= s.near_days,
    'stage', stage, 'refund_due', refund_due);
end $$;

-- ── 5. How a dealer pays: late deposits and late balances of the last 12 months ──
create or replace function public.money_rating(p_ap uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  today date := public.money_today(); o record; c jsonb; part record; paid_on date; until_ date;
  lates int := 0; longest int := 0; now_late int := 0; seen int := 0; d int;
begin
  for o in select * from public.money_orders where ap_id = p_ap and kind = 'dealer' and invoiced_on is not null and status <> 'cancelled' loop
    seen := seen + 1;
    c := public.money_calc(o.id);
    now_late := greatest(now_late, (c ->> 'late_days')::int);
    for part in select * from (values (o.deposit_due, (c ->> 'deposit')::numeric), (o.balance_due, (c ->> 'total')::numeric)) v(due, need) loop
      continue when part.due is null or part.need <= 0 or part.due < today - 365;
      -- the day the money that arrived first covered this part
      select min(x.paid_on) into paid_on from (
        select p.paid_on, sum(case when p.kind = 'refund' then -p.amount else p.amount end) over (order by p.paid_on, p.created_at, p.id) as run
        from public.money_payments p where p.order_id = o.id and p.status = 'confirmed') x where x.run >= part.need;
      until_ := coalesce(paid_on, o.closed_on, today);
      d := until_ - part.due;
      if d > 0 then lates := lates + 1; longest := greatest(longest, d); end if;
    end loop;
  end loop;
  return jsonb_build_object('rating', case when lates >= 3 or now_late > 7 then 'poor' when lates >= 1 then 'watch' else 'good' end,
    'lates', lates, 'longest', longest, 'late_now', now_late, 'orders', seen);
end $$;

do $$
declare f text;
begin
  foreach f in array array['money_who()', 'money_need_staff()', 'money_need_admin()', 'money_log(uuid,text)', 'money_tell_dealer(uuid,text,text,text,text)',
    'money_tell_staff(uuid,text,text,text,text)', 'money_calc(uuid)', 'money_rating(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

-- ── 6. Staff: settings and dealer deposit ──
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
    updated_at = now(), updated_name = public.money_who()
  where id;
  if exists (select 1 from public.money_settings where id and cust_dep_mode = 'percent' and cust_dep_value > 100) then raise exception 'A percentage cannot be above 100'; end if;
end $$;

create or replace function public.dealer_deposit_set(p_ap uuid, p_pct numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  if p_pct is null or p_pct < 20 or p_pct > 50 then raise exception 'The deposit is between 20%% and 50%%'; end if;
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Not a dealer'; end if;
  insert into public.dealer_money (ap_id, deposit_pct, updated_name) values (p_ap, p_pct, public.money_who())
    on conflict (ap_id) do update set deposit_pct = excluded.deposit_pct, updated_at = now(), updated_name = excluded.updated_name;
end $$;

-- ── 7. Staff: make and change orders ──
create or replace function public.money_order_from_bid(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.bids; ap public.profiles; l public.lots; s public.money_settings; fee numeric; band record; new_id uuid; car_ text; free_ boolean;
begin
  perform public.money_need_staff();
  select * into b from public.bids where id = p_bid;
  if b.id is null or b.status <> 'won' or coalesce(b.final_price_jpy, 0) <= 0 then raise exception 'Only a won bid with a final price can become an order'; end if;
  if exists (select 1 from public.money_orders where bid_id = b.id) then raise exception 'This bid already has an order'; end if;
  select * into ap from public.profiles where id = b.ap_id;
  select * into l from public.lots where id = b.lot_id;
  select * into s from public.money_settings where id;
  car_ := coalesce(nullif(btrim(concat_ws(' ', l.brand, l.model, l.mfg_year::text, case when l.lot_no is not null then '(' || concat_ws(' lot ', l.venue, l.lot_no::text) || ')' end)), ''), 'Car from a won bid');
  insert into public.money_orders (no, kind, currency, bid_id, ap_id, party_name, party_phone, party_email, car, lot_id, bought_on, created_name)
  values ('D-' || lpad(nextval('public.money_order_seq')::text, 4, '0'), 'dealer', 'JPY', b.id, ap.id, coalesce(nullif(ap.company_name, ''), nullif(ap.contact_name, ''), ap.email, 'Dealer'),
          ap.phone, ap.email, car_, b.lot_id, coalesce((b.decided_at at time zone 'Asia/Kuala_Lumpur')::date, public.money_today()), public.money_who())
  returning id into new_id;
  insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Car price at auction', b.final_price_jpy, 1);
  -- agent fee and shipping: the CIF table; a Free dealer pays the extra on top
  select value, mode into band from public.cif_rates where active and from_jpy <= b.final_price_jpy and (to_jpy is null or b.final_price_jpy < to_jpy) order by from_jpy desc limit 1;
  if band.value is not null then
    fee := case when band.mode = 'percent' then round(b.final_price_jpy * band.value / 100) else band.value end;
    free_ := public.effective_tier(ap.tier, ap.expires_at) = 'free';
    if free_ then fee := fee + s.normal_extra_jpy; end if;
    if fee <> 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (' || case when free_ then 'normal rate' else 'member rate' end || ')', fee, 2); end if;
  end if;
  perform public.money_log(new_id, 'Order made from the won bid' || case when band.value is null then '. No fee band fits this price: add the agent fee by hand' else '' end);
  return new_id;
end $$;

create or replace function public.money_order_new_customer(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.money_settings; new_id uuid; pt text := coalesce(p ->> 'pay_type', 'cash'); mode_ text;
begin
  perform public.money_need_staff();
  select * into s from public.money_settings where id;
  if btrim(coalesce(p ->> 'party_name', '')) = '' then raise exception 'Enter the customer''s name'; end if;
  if btrim(coalesce(p ->> 'car', '')) = '' then raise exception 'Say which car (or what they are looking for)'; end if;
  if pt not in ('cash', 'loan') then raise exception 'Cash or loan'; end if;
  mode_ := coalesce(nullif(p ->> 'dep_mode', ''), s.cust_dep_mode);
  insert into public.money_orders (no, kind, currency, party_name, party_phone, party_email, car, pay_type, body_price, total_price, dep_mode, dep_value, booking_amount, deposit_due, note, created_name)
  values ('C-' || lpad(nextval('public.money_order_seq')::text, 4, '0'), 'customer', 'MYR', btrim(p ->> 'party_name'), nullif(btrim(p ->> 'party_phone'), ''), nullif(btrim(p ->> 'party_email'), ''),
          btrim(p ->> 'car'), pt, (nullif(p ->> 'body_price', ''))::numeric, (nullif(p ->> 'total_price', ''))::numeric, mode_,
          coalesce((nullif(p ->> 'dep_value', ''))::numeric, case when mode_ = s.cust_dep_mode then s.cust_dep_value end),
          case when pt = 'loan' then coalesce((nullif(p ->> 'booking_amount', ''))::numeric, s.booking_default) end,
          (nullif(p ->> 'deposit_due', ''))::date, nullif(btrim(p ->> 'note'), ''), public.money_who())
  returning id into new_id;
  if exists (select 1 from public.money_orders where id = new_id and (dep_value is null or (dep_mode = 'percent' and dep_value > 100))) then raise exception 'Enter the deposit: an amount, or a percentage up to 100'; end if;
  perform public.money_log(new_id, 'Customer order made (' || pt || ')');
  return new_id;
end $$;

-- only the keys that are sent are changed
create or replace function public.money_order_save(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; n public.money_orders; s public.money_settings; k text; changed text[] := '{}'; allowed text[];
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.status <> 'open' and exists (select 1 from jsonb_object_keys(p) x where x not in ('note', 'delivered_on')) then raise exception 'This order is closed'; end if;
  allowed := array['party_name', 'party_phone', 'party_email', 'car', 'eta', 'vessel', 'bl_no', 'bought_on', 'arrived_on', 'delivered_on', 'balance_due', 'note'];
  if o.kind = 'customer' then
    allowed := allowed || array['pay_type', 'body_price', 'total_price', 'dep_mode', 'dep_value', 'booking_amount', 'deposit_due', 'loan_bank', 'loan_amount', 'loan_status', 'lou_date', 'unit_agreed_on'];
  else allowed := allowed || array['deposit_due']; end if;
  for k in select jsonb_object_keys(p) loop
    if not k = any (allowed) then raise exception 'This cannot be changed here: %', k; end if;
  end loop;
  select * into s from public.money_settings where id;
  n := jsonb_populate_record(o, (select coalesce(jsonb_object_agg(key, case when value = '""'::jsonb then 'null'::jsonb else value end), '{}') from jsonb_each(p)));
  if btrim(coalesce(n.party_name, '')) = '' or btrim(coalesce(n.car, '')) = '' then raise exception 'The name and the car cannot be empty'; end if;
  if n.dep_mode = 'percent' and n.dep_value > 100 then raise exception 'A percentage cannot be above 100'; end if;
  -- a dealer's balance is due before the ship arrives, unless staff set another date in the same save
  if n.kind = 'dealer' and (p ? 'eta') and not (p ? 'balance_due') then n.balance_due := n.eta - s.balance_before_eta; end if;
  for k in select key from jsonb_each(to_jsonb(n)) e where e.value is distinct from (to_jsonb(o) -> e.key) loop
    changed := changed || (k || ': ' || coalesce(to_jsonb(n) ->> k, '(empty)'));
  end loop;
  if cardinality(changed) = 0 then return; end if;
  update public.money_orders set party_name = n.party_name, party_phone = n.party_phone, party_email = n.party_email, car = n.car, pay_type = n.pay_type,
    body_price = n.body_price, total_price = n.total_price, dep_mode = n.dep_mode, dep_value = n.dep_value, booking_amount = n.booking_amount,
    deposit_due = n.deposit_due, balance_due = n.balance_due, eta = n.eta, vessel = n.vessel, bl_no = n.bl_no, loan_bank = n.loan_bank, loan_amount = n.loan_amount,
    loan_status = coalesce(n.loan_status, 'none'), lou_date = n.lou_date, unit_agreed_on = n.unit_agreed_on, bought_on = n.bought_on, arrived_on = n.arrived_on,
    delivered_on = n.delivered_on, note = n.note
  where id = o.id;
  perform public.money_log(o.id, 'Changed ' || array_to_string(changed, '; '));
  if o.kind = 'dealer' then
    if n.vessel is distinct from o.vessel and n.vessel is not null then perform public.money_tell_dealer(o.id, 'order_stage', 'Shipped: ' || n.car, concat_ws(' · ', n.vessel, 'ETA ' || n.eta::text)); end if;
    if n.arrived_on is distinct from o.arrived_on and n.arrived_on is not null then perform public.money_tell_dealer(o.id, 'order_stage', 'Arrived: ' || n.car, null); end if;
  end if;
end $$;

create or replace function public.money_charges_save(p_id uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; before_ numeric; after_ numeric; r record; i int := 0;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has invoice lines'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if o.invoiced_on is not null and not public.is_admin() then raise exception 'The invoice is issued: only an admin can change it'; end if;
  select coalesce(sum(amount), 0) into before_ from public.money_charges where order_id = o.id;
  delete from public.money_charges where order_id = o.id;
  for r in select * from jsonb_to_recordset(coalesce(p_lines, '[]')) as x(label text, amount numeric) loop
    if btrim(coalesce(r.label, '')) = '' or coalesce(r.amount, 0) = 0 then raise exception 'Every line needs a description and an amount'; end if;
    i := i + 1;
    insert into public.money_charges (order_id, label, amount, sort) values (o.id, btrim(r.label), r.amount, i);
  end loop;
  select coalesce(sum(amount), 0) into after_ from public.money_charges where order_id = o.id;
  if after_ <= 0 then raise exception 'The total must be above zero'; end if;
  if after_ <> before_ then
    perform public.money_log(o.id, 'Invoice total changed from ' || public.money_fmt('JPY', before_) || ' to ' || public.money_fmt('JPY', after_));
    if o.invoiced_on is not null then perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || o.no || ' changed', 'New total ' || public.money_fmt('JPY', after_)); end if;
  end if;
end $$;

create or replace function public.money_invoice(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; pct numeric; c jsonb;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' or o.status <> 'open' then raise exception 'Only an open dealer order can be invoiced'; end if;
  if o.invoiced_on is not null then raise exception 'The invoice is already issued'; end if;
  if (select coalesce(sum(amount), 0) from public.money_charges where order_id = o.id) <= 0 then raise exception 'Add the invoice lines first'; end if;
  select deposit_pct into pct from public.dealer_money where ap_id = o.ap_id;
  if pct is null then raise exception 'Set this dealer''s deposit %% first'; end if;
  select * into s from public.money_settings where id;
  update public.money_orders set invoiced_on = public.money_today(), dep_mode = 'percent', dep_value = pct,
    deposit_due = public.money_today() + s.dealer_dep_days, balance_due = coalesce(balance_due, eta - s.balance_before_eta) where id = o.id;
  c := public.money_calc(o.id);
  perform public.money_log(o.id, 'Invoice issued: ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || ', deposit ' || pct || '% due ' || to_char(public.money_today() + s.dealer_dep_days, 'DD Mon YYYY'));
  perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || o.no || ': ' || o.car,
    'Total ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || '. Deposit ' || public.money_fmt('JPY', (c ->> 'deposit')::numeric) || ' due ' || to_char(public.money_today() + s.dealer_dep_days, 'DD Mon YYYY') || '.');
end $$;

-- ── 8. Money: record (staff), confirm (admin), void ──
create or replace function public.money_payment_save(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'paid_on', ''))::date;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount that arrived'; end if;
  if kind_ is null or kind_ not in ('booking', 'deposit', 'balance', 'other', 'refund') then raise exception 'Choose what the money is for'; end if;
  if o.status <> 'open' and kind_ <> 'refund' then raise exception 'This order is closed'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the money moved (not in the future)'; end if;
  if ref_ is null then raise exception 'Enter the bank reference from the statement'; end if;
  if exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id is distinct from (nullif(p ->> 'payment_id', ''))::uuid) then
    raise exception 'This bank reference is already used'; end if;
  if kind_ = 'refund' and amt > (public.money_calc(o.id) ->> 'net')::numeric then raise exception 'The refund is more than what was received'; end if;
  if nullif(p ->> 'payment_id', '') is not null then
    select * into pay from public.money_payments where id = (p ->> 'payment_id')::uuid and order_id = o.id;
    if pay.id is null or pay.status <> 'waiting' then raise exception 'That slip is not waiting any more'; end if;
    update public.money_payments set kind = kind_, amount = amt, paid_on = day_, bank_ref = ref_, note = coalesce(nullif(btrim(p ->> 'note'), ''), note),
      status = 'recorded', recorded_name = public.money_who() where id = pay.id;
    id_ := pay.id;
  else
    insert into public.money_payments (order_id, kind, amount, paid_on, bank_ref, sent_myr, note, slip_path, recorded_name)
    values (o.id, kind_, amt, day_, ref_, (nullif(p ->> 'sent_myr', ''))::numeric, nullif(btrim(p ->> 'note'), ''), nullif(p ->> 'slip_path', ''), public.money_who())
    returning id into id_;
  end if;
  perform public.money_log(o.id, 'Recorded ' || kind_ || ' ' || public.money_fmt(o.currency, amt) || ', bank ref ' || ref_ || ' (waiting for an admin to confirm)');
  return id_;
end $$;

create or replace function public.money_payment_confirm(p_payment uuid) returns text
language plpgsql security definer set search_path = public as $$
declare pay public.money_payments; o public.money_orders; rn text;
begin
  perform public.money_need_admin();
  select * into pay from public.money_payments where id = p_payment for update;
  if pay.id is null or pay.status <> 'recorded' then raise exception 'Only a recorded payment can be confirmed'; end if;
  select * into o from public.money_orders where id = pay.order_id for update;
  if pay.kind = 'refund' and pay.amount > (public.money_calc(o.id) ->> 'net')::numeric then raise exception 'The refund is more than what was received'; end if;
  rn := case when pay.kind = 'refund' then 'RF-' else 'R-' end || lpad(nextval('public.money_receipt_seq')::text, 6, '0');
  update public.money_payments set status = 'confirmed', receipt_no = rn, confirmed_at = now(), confirmed_name = public.money_who() where id = pay.id;
  perform public.money_log(o.id, 'Confirmed ' || pay.kind || ' ' || public.money_fmt(o.currency, pay.amount) || ', receipt ' || rn);
  perform public.money_tell_dealer(o.id, 'money', case when pay.kind = 'refund' then 'Refund made: ' else 'Payment received: ' end || public.money_fmt(o.currency, pay.amount), 'Order ' || o.no || ', receipt ' || rn);
  return rn;
end $$;

create or replace function public.money_payment_void(p_payment uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare pay public.money_payments; o public.money_orders;
begin
  perform public.money_need_staff();
  select * into pay from public.money_payments where id = p_payment for update;
  if pay.id is null or pay.status = 'void' then raise exception 'Payment not found'; end if;
  if pay.status = 'confirmed' then perform public.money_need_admin(); end if;
  if btrim(coalesce(p_reason, '')) = '' then raise exception 'Say why'; end if;
  select * into o from public.money_orders where id = pay.order_id;
  update public.money_payments set status = 'void', void_reason = btrim(p_reason), void_name = public.money_who(), voided_at = now() where id = pay.id;
  perform public.money_log(o.id, 'Voided ' || pay.kind || ' ' || public.money_fmt(o.currency, pay.amount) || coalesce(' (receipt ' || pay.receipt_no || ')', '') || ': ' || btrim(p_reason));
  if pay.source = 'dealer' or pay.status = 'confirmed' then perform public.money_tell_dealer(o.id, 'money', 'Payment not accepted: ' || public.money_fmt(o.currency, pay.amount), btrim(p_reason)); end if;
end $$;

-- ── 9. Close an order (admin) ──
create or replace function public.money_order_close(p_id uuid, p_status text, p_reason text default null, p_loss numeric default null, p_refund boolean default null) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; c jsonb;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.status <> 'open' then raise exception 'This order is not open'; end if;
  c := public.money_calc(o.id);
  if (c ->> 'waiting_n')::int > 0 then raise exception 'Confirm or void the waiting payments first'; end if;
  if p_status = 'completed' then
    if (c ->> 'outstanding')::numeric > 0 then raise exception 'Money is still outstanding'; end if;
  elsif p_status = 'cancelled' then
    if btrim(coalesce(p_reason, '')) = '' then raise exception 'Say why'; end if;
    if p_refund is null then raise exception 'Say whether the money is refunded'; end if;
  elsif p_status = 'resold' then
    if o.kind <> 'dealer' then raise exception 'Only a dealer order can be marked as resold'; end if;
    if btrim(coalesce(p_reason, '')) = '' then raise exception 'Say what happened'; end if;
    if p_loss is null or p_loss < 0 then raise exception 'Enter the loss (0 if none)'; end if;
  else raise exception 'Unknown choice'; end if;
  update public.money_orders set status = p_status, closed_reason = nullif(btrim(p_reason), ''), closed_on = public.money_today(),
    loss_amount = case when p_status = 'resold' then p_loss end, refundable = case when p_status = 'cancelled' then p_refund end where id = o.id;
  perform public.money_log(o.id, 'Order ' || p_status || coalesce(': ' || nullif(btrim(p_reason), ''), '')
    || case when p_status = 'resold' then ', loss ' || public.money_fmt(o.currency, p_loss) when p_status = 'cancelled' then case when p_refund then ', money to be refunded' else ', no refund' end else '' end);
end $$;

-- ── 10. Documents (staff) ──
create or replace function public.money_doc_add(p_order uuid, p_name text, p_path text, p_visible boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid;
begin
  perform public.money_need_staff();
  if not exists (select 1 from public.money_orders where id = p_order) then raise exception 'Order not found'; end if;
  insert into public.money_docs (order_id, name, path, dealer_visible, created_name) values (p_order, btrim(p_name), p_path, coalesce(p_visible, false), public.money_who()) returning id into id_;
  perform public.money_log(p_order, 'Document added: ' || btrim(p_name) || case when p_visible then ' (dealer may see)' else ' (staff only)' end);
  return id_;
end $$;

create or replace function public.money_doc_set(p_doc uuid, p_visible boolean, p_remove boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare d public.money_docs;
begin
  perform public.money_need_staff();
  select * into d from public.money_docs where id = p_doc;
  if d.id is null then raise exception 'Document not found'; end if;
  if p_remove then delete from public.money_docs where id = d.id; perform public.money_log(d.order_id, 'Document removed: ' || d.name);
  else update public.money_docs set dealer_visible = p_visible where id = d.id; perform public.money_log(d.order_id, d.name || case when p_visible then ': dealer may see it' else ': staff only' end); end if;
end $$;

-- ── 11. Staff screens ──
create or replace function public.money_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object(
    'today', public.money_today(),
    'settings', (select to_jsonb(s) - 'id' from public.money_settings s where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'kind', o.kind, 'currency', o.currency, 'party', o.party_name, 'phone', o.party_phone, 'ap_id', o.ap_id,
        'car', o.car, 'pay_type', o.pay_type, 'status', o.status, 'created_at', o.created_at) || public.money_calc(o.id) order by o.created_at desc)
      from public.money_orders o where o.status = 'open' or o.created_at > now() - interval '1 year'), '[]'),
    'ratings', coalesce((select jsonb_object_agg(x.ap_id, public.money_rating(x.ap_id)) from (select distinct ap_id from public.money_orders where kind = 'dealer' and ap_id is not null) x), '{}'),
    'won_bids', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'dealer', coalesce(nullif(p.company_name, ''), p.contact_name, p.email), 'price', b.final_price_jpy,
        'car', concat_ws(' ', l.brand, l.model, l.mfg_year::text)) order by b.decided_at desc)
      from public.bids b join public.profiles p on p.id = b.ap_id left join public.lots l on l.id = b.lot_id
      where b.status = 'won' and coalesce(b.final_price_jpy, 0) > 0 and not exists (select 1 from public.money_orders o where o.bid_id = b.id)), '[]'));
end $$;

create or replace function public.money_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id;
  if o.id is null then raise exception 'Order not found'; end if;
  return jsonb_build_object('order', to_jsonb(o), 'calc', public.money_calc(o.id), 'today', public.money_today(),
    'settings', (select to_jsonb(s) - 'id' from public.money_settings s where id),
    'charges', coalesce((select jsonb_agg(jsonb_build_object('label', label, 'amount', amount) order by sort, id) from public.money_charges where order_id = o.id), '[]'),
    'payments', coalesce((select jsonb_agg(to_jsonb(p) order by p.paid_on desc, p.created_at desc) from public.money_payments p where p.order_id = o.id), '[]'),
    'docs', coalesce((select jsonb_agg(to_jsonb(d) order by d.created_at) from public.money_docs d where d.order_id = o.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('detail', detail, 'by', by_name, 'at', at) order by id desc) from public.money_events where order_id = o.id), '[]'),
    'deposit_pct', (select deposit_pct from public.dealer_money where ap_id = o.ap_id),
    'rating', case when o.kind = 'dealer' and o.ap_id is not null then public.money_rating(o.ap_id) end,
    'dealer_status', (select status from public.profiles where id = o.ap_id));
end $$;

create or replace function public.dealer_money_info(p_ap uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('deposit_pct', (select deposit_pct from public.dealer_money where ap_id = p_ap), 'rating', public.money_rating(p_ap));
end $$;

-- ── 12. Dealer: my orders, my late payments, send a slip ──
create or replace function public.my_money() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if not (public.is_active_ap() and public.session_ok()) then raise exception 'Sign in as a dealer'; end if;
  return jsonb_build_object('today', public.money_today(), 'account', (select jp_account from public.money_settings where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'car', o.car, 'currency', o.currency, 'status', o.status, 'invoiced_on', o.invoiced_on,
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

create or replace function public.my_late() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_active_ap() and public.session_ok()) then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', o.no, 'car', o.car, 'amount', c.c -> 'next_amount', 'what', c.c -> 'next_what', 'days', c.c -> 'late_days', 'currency', o.currency))
    from public.money_orders o cross join lateral (select public.money_calc(o.id) c) c
    where o.ap_id = auth.uid() and o.kind = 'dealer' and o.status = 'open' and (c.c ->> 'late_days')::int > 0), '[]');
end $$;

create or replace function public.money_slip_submit(p_order uuid, p_amount numeric, p_paid_on date, p_path text, p_sent_myr numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; c jsonb; id_ uuid;
begin
  if not (public.is_active_ap() and public.session_ok()) then raise exception 'Sign in as a dealer'; end if;
  select * into o from public.money_orders where id = p_order and ap_id = auth.uid() and kind = 'dealer';
  if o.id is null or o.status <> 'open' or o.invoiced_on is null then raise exception 'This order cannot take a payment'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'Enter the amount in yen'; end if;
  if p_paid_on is null or p_paid_on > public.money_today() then raise exception 'Enter the day you made the transfer'; end if;
  if coalesce(p_path, '') not like auth.uid()::text || '/' || o.id::text || '/%' then raise exception 'Attach the payment slip'; end if;
  if (select count(*) from public.money_payments where order_id = o.id and status = 'waiting') >= 5 then raise exception 'Several slips are already waiting. Please let us check them first'; end if;
  c := public.money_calc(o.id);
  insert into public.money_payments (order_id, kind, amount, paid_on, sent_myr, slip_path, source, status)
    values (o.id, case when (c ->> 'deposit_left')::numeric > 0 then 'deposit' else 'balance' end, p_amount, p_paid_on, p_sent_myr, p_path, 'dealer', 'waiting') returning id into id_;
  insert into public.money_events (order_id, detail, by_name) values (o.id, 'Dealer sent a slip for ' || public.money_fmt('JPY', p_amount), o.party_name);
  perform public.money_tell_staff(o.id, 'money_slip', 'Payment slip: ' || o.party_name, o.no || ' · ' || public.money_fmt('JPY', p_amount));
  return id_;
end $$;

-- ── 13. Daily reminders (run by the daily job) ──
create or replace function public.money_reminders() returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; c jsonb; near_ int := 0; late_ int := 0; today date := public.money_today(); week text; amt text;
begin
  if auth.uid() is not null and not public.is_staff() then raise exception 'Staff only'; end if;
  week := to_char(today, 'IYYY-IW');
  for o in select * from public.money_orders where status = 'open' loop
    c := public.money_calc(o.id);
    continue when c ->> 'next_what' is null;
    amt := public.money_fmt(o.currency, (c ->> 'next_amount')::numeric);
    if (c ->> 'late_days')::int > 0 then
      -- the dealer and the staff: at most once a week for each order and kind of money
      if public.money_tell_dealer(o.id, 'money_late', 'Payment late: ' || amt, o.no || ' ' || o.car || ' · ' || (c ->> 'next_what') || ' is ' || (c ->> 'late_days') || ' day(s) late', 'money-late:' || o.id || ':' || (c ->> 'next_what') || ':' || week) then late_ := late_ + 1; end if;
      perform public.money_tell_staff(o.id, 'money_late', 'Late: ' || o.party_name || ' ' || amt, o.no || ' · ' || (c ->> 'next_what') || ' · ' || (c ->> 'late_days') || ' day(s)', 'money-late:' || o.id || ':' || (c ->> 'next_what') || ':' || week);
    elsif (c ->> 'near')::boolean then
      if public.money_tell_dealer(o.id, 'money_due', 'Payment due soon: ' || amt, o.no || ' ' || o.car || ' · ' || (c ->> 'next_what') || ' due ' || to_char((c ->> 'next_due')::date, 'DD Mon YYYY'), 'money-near:' || o.id || ':' || (c ->> 'next_what') || ':' || (c ->> 'next_due')) then near_ := near_ + 1; end if;
    end if;
  end loop;
  return jsonb_build_object('late_told', late_, 'near_told', near_);
end $$;

do $$
declare f text;
begin
  foreach f in array array['money_settings_save(jsonb)', 'dealer_deposit_set(uuid,numeric)', 'money_order_from_bid(uuid)', 'money_order_new_customer(jsonb)', 'money_order_save(uuid,jsonb)',
    'money_charges_save(uuid,jsonb)', 'money_invoice(uuid)', 'money_payment_save(uuid,jsonb)', 'money_payment_confirm(uuid)', 'money_payment_void(uuid,text)',
    'money_order_close(uuid,text,text,numeric,boolean)', 'money_doc_add(uuid,text,text,boolean)', 'money_doc_set(uuid,boolean,boolean)', 'money_list()', 'money_get(uuid)',
    'dealer_money_info(uuid)', 'my_money()', 'my_late()', 'money_slip_submit(uuid,numeric,date,text,numeric)', 'money_reminders()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  execute 'grant execute on function public.money_reminders() to service_role';
end $$;

-- ── 14. Files: slips and documents, in a private bucket ──
create or replace function public.money_can_read(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (public.is_active_ap() and public.session_ok() and (
       exists (select 1 from public.money_docs d join public.money_orders o on o.id = d.order_id where d.path = p_path and d.dealer_visible and o.ap_id = auth.uid())
    or exists (select 1 from public.money_payments p join public.money_orders o on o.id = p.order_id where p.slip_path = p_path and p.source = 'dealer' and o.ap_id = auth.uid()))) $$;

create or replace function public.money_can_upload(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (public.is_active_ap() and public.session_ok() and split_part(p_path, '/', 1) = auth.uid()::text
    and exists (select 1 from public.money_orders o where o.ap_id = auth.uid() and o.status = 'open' and o.id::text = split_part(p_path, '/', 2))) $$;
revoke all on function public.money_can_read(text), public.money_can_upload(text) from public, anon;
grant execute on function public.money_can_read(text), public.money_can_upload(text) to authenticated;

do $$ begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('order-files', 'order-files', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic'])
    on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  drop policy if exists order_files_read on storage.objects;
  create policy order_files_read on storage.objects for select to authenticated using (bucket_id = 'order-files' and public.money_can_read(name));
  drop policy if exists order_files_add on storage.objects;
  create policy order_files_add on storage.objects for insert to authenticated with check (bucket_id = 'order-files' and public.money_can_upload(name));
  drop policy if exists order_files_remove on storage.objects;
  create policy order_files_remove on storage.objects for delete to authenticated using (bucket_id = 'order-files' and (select public.is_staff()));
end $$;
