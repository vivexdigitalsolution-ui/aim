-- 91: the winning price is only for dealers who ask for it.
--
--   A dealer offers the most they will pay for the car. If we win:
--     * a dealer marked "sees the won price" pays the winning price, plus CIF and shipping;
--     * every other dealer pays their offer (plus CIF and shipping unless the offer includes it), and never sees the winning price.
--
--   The mark is kept per dealer and copied to each new order. Staff can change it on one order.
--   Dealers can no longer read the bids table itself: they get their orders from my_bids(), which leaves out what they may not see.
--
-- Run after 90. Safe to run twice.

-- 1. the dealer's agreement: staff only
create table if not exists public.dealer_terms (
  ap_id          uuid primary key references public.profiles(id) on delete cascade,
  sees_won_price boolean not null default false,
  updated_at     timestamptz not null default now(),
  updated_by     uuid references public.profiles(id) on delete set null default auth.uid()
);
alter table public.dealer_terms enable row level security;
drop policy if exists dealer_terms_staff on public.dealer_terms;
create policy dealer_terms_staff on public.dealer_terms for select to authenticated using (public.is_staff());
revoke all on public.dealer_terms from anon, authenticated;
grant select on public.dealer_terms to authenticated;

-- Changing the dealer's mark also changes their orders that have no result yet. Finished orders keep what they had.
create or replace function public.dealer_won_price_set(p_ap uuid, p_sees boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_sees is null then raise exception 'Choose yes or no'; end if;
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Not a dealer'; end if;
  insert into public.dealer_terms (ap_id, sees_won_price) values (p_ap, p_sees)
    on conflict (ap_id) do update set sees_won_price = excluded.sees_won_price, updated_at = now(), updated_by = auth.uid();
  update public.bids set show_won_price = p_sees where ap_id = p_ap and status in ('pending', 'placed') and show_won_price is distinct from p_sees;
end $$;
revoke all on function public.dealer_won_price_set(uuid, boolean) from public, anon;
grant execute on function public.dealer_won_price_set(uuid, boolean) to authenticated;

-- 2. "not shown" becomes the normal case. On the first run only: orders already invoiced keep showing the price (the invoice already says it).
do $$
begin
  if (select column_default from information_schema.columns where table_schema = 'public' and table_name = 'bids' and column_name = 'show_won_price') ilike 'true%' then
    alter table public.bids alter column show_won_price set default false;
    update public.bids b set show_won_price = false
      where not exists (select 1 from public.money_orders o where o.bid_id = b.id)
        and not coalesce((select t.sees_won_price from public.dealer_terms t where t.ap_id = b.ap_id), false);
    -- the "you won" alerts already sent for those orders named the winning price
    update public.notifications n set body = 'Your price JPY ' || to_char(coalesce(b.offer_jpy, b.max_bid_jpy), 'FM999,999,999')
      from public.bids b
      where n.kind = 'bid_won' and n.user_id = b.ap_id and n.lot_id = b.lot_id and b.status = 'won' and not b.show_won_price;
  end if;
end $$;

create or replace function public.bids_deal_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.is_staff() then return new; end if;
  if tg_op = 'INSERT' then
    if new.deal_basis <> 'bid_plus_fixed' or new.offer_jpy is not null or new.fixed_charge_jpy is not null or new.show_won_price is not false or new.giveback_jpy <> 0 then
      raise exception 'Only staff set the deal terms' using errcode = '42501';
    end if;
  elsif new.deal_basis is distinct from old.deal_basis or new.offer_jpy is distinct from old.offer_jpy or new.fixed_charge_jpy is distinct from old.fixed_charge_jpy
     or new.show_won_price is distinct from old.show_won_price or new.giveback_jpy is distinct from old.giveback_jpy then
    raise exception 'Only staff set the deal terms' using errcode = '42501';
  end if;
  return new;
end $$;

-- Runs after the guard above (triggers run in name order): copies the dealer's mark to a new order, and drops an agreed amount
-- that is out of date when the dealer changes their own offer.
create or replace function public.bids_terms() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.show_won_price := new.show_won_price or coalesce((select t.sees_won_price from public.dealer_terms t where t.ap_id = new.ap_id), false);
  elsif new.max_bid_jpy is distinct from old.max_bid_jpy and auth.uid() = new.ap_id then
    new.offer_jpy := null;
  end if;
  return new;
end $$;
drop trigger if exists bids_terms_trg on public.bids;
create trigger bids_terms_trg before insert or update on public.bids for each row execute function public.bids_terms();

-- 3. a dealer reads their own orders through this, never the table
create or replace function public.owns_bid(p_bid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bids b where b.id = p_bid and b.ap_id = auth.uid());
$$;
revoke all on function public.owns_bid(uuid) from public, anon;
grant execute on function public.owns_bid(uuid) to authenticated;

drop policy if exists order_updates_own on public.order_updates;
create policy order_updates_own on public.order_updates for select to authenticated using (public.owns_bid(bid_id));

create or replace function public.my_bids() returns setof jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', b.id, 'lot_id', b.lot_id, 'status', b.status, 'max_bid_jpy', b.max_bid_jpy, 'ap_note', b.ap_note, 'team_note', b.team_note,
    'created_at', b.created_at, 'decided_at', b.decided_at,
    'sees_won_price', b.show_won_price,
    'final_price_jpy', case when b.status = 'won' and b.show_won_price then b.final_price_jpy end,
    -- what a dealer who does not see the winning price pays for the car
    'your_price_jpy', case when b.status = 'won' and not b.show_won_price then greatest(0, coalesce(b.offer_jpy, b.max_bid_jpy) - b.giveback_jpy) end,
    'cif_included', b.deal_basis = 'cif',
    'lots', (select jsonb_build_object('brand', l.brand, 'model', l.model, 'mfg_year', l.mfg_year, 'venue', l.venue, 'lot_no', l.lot_no, 'photos', l.photos, 'bid_deadline', l.bid_deadline)
             from public.lots l where l.id = b.lot_id))
  from public.bids b
  where b.ap_id = auth.uid()
  order by b.created_at desc
  limit 300;
$$;
revoke all on function public.my_bids() from public, anon;
grant execute on function public.my_bids() to authenticated;

drop policy if exists bids_own on public.bids;

-- so the bid box can say what a new order means for this dealer
create or replace function public.my_sees_won_price() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select sees_won_price from public.dealer_terms where ap_id = auth.uid()), false);
$$;
revoke all on function public.my_sees_won_price() from public, anon;
grant execute on function public.my_sees_won_price() to authenticated;

-- 4. the "you won" alert
create or replace function public.bids_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare who text; car text; yen text;
begin
  select coalesce(company_name, contact_name, email, 'A dealer') into who from public.profiles where id = new.ap_id;
  select brand || ' ' || model into car from public.lots where id = new.lot_id;
  yen := 'JPY ' || to_char(new.max_bid_jpy, 'FM999,999,999');
  if tg_op = 'INSERT' then
    perform public.notify_staff('new_bid', 'New bid order: ' || coalesce(car, 'a car'), who || ' · ' || yen, '/bids', new.lot_id);
  elsif tg_op = 'UPDATE' then
    if new.status = 'pending' and old.status = 'pending' and new.max_bid_jpy is distinct from old.max_bid_jpy then
      perform public.notify_staff('bid_changed', 'Bid order changed: ' || coalesce(car, 'a car'), who || ' · now ' || yen, '/bids', new.lot_id);
    elsif new.status = 'cancelled' and old.status is distinct from 'cancelled' then
      perform public.notify_staff('bid_cancelled', 'Bid order cancelled: ' || coalesce(car, 'a car'), who || ' · was ' || yen, '/bids', new.lot_id);
    elsif new.status is distinct from old.status and new.status in ('placed', 'won', 'lost', 'rejected') then
      insert into public.notifications (user_id, kind, title, body, link, lot_id) values (
        new.ap_id, 'bid_' || new.status,
        case new.status when 'placed' then 'Your bid was placed' when 'won' then 'You won the car' when 'lost' then 'Not won this time' else 'Your bid was rejected' end || ': ' || coalesce(car, 'a car'),
        case when new.status <> 'won' then coalesce(new.team_note, yen)
             when new.show_won_price then 'Winning price JPY ' || to_char(coalesce(new.final_price_jpy, 0), 'FM999,999,999')
             else 'Your price JPY ' || to_char(greatest(0, coalesce(new.offer_jpy, new.max_bid_jpy) - new.giveback_jpy), 'FM999,999,999') end,
        '/orders', new.lot_id);
    end if;
  end if;
  return null;
end $$;

-- 5. the invoice made from a won bid
create or replace function public.money_order_from_bid(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.bids; ap public.profiles; l public.lots; s public.money_settings; fee numeric; band record; new_id uuid; car_ text; free_ boolean;
        price numeric; all_in boolean;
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
  -- the car: the winning price for a dealer who sees it, otherwise the amount they offered
  price := case when b.show_won_price then b.final_price_jpy else coalesce(b.offer_jpy, b.max_bid_jpy) end;
  all_in := not b.show_won_price and b.deal_basis = 'cif';
  insert into public.money_charges (order_id, label, amount, sort)
  values (new_id, case when b.show_won_price then 'Car price at auction' when all_in then 'Car price, CIF and shipping included' else 'Car price' end, price, 1);
  if b.giveback_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Discount', -least(b.giveback_jpy, price), 3); end if;
  -- CIF and shipping on top: the amount agreed on this order, else the CIF table (a Free dealer pays the extra on top)
  if not all_in then
    if b.fixed_charge_jpy is not null then
      if b.fixed_charge_jpy <> 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (agreed)', b.fixed_charge_jpy, 2); end if;
    else
      select value, mode into band from public.cif_rates where active and from_jpy <= price and (to_jpy is null or price < to_jpy) order by from_jpy desc limit 1;
      if band.value is not null then
        fee := case when band.mode = 'percent' then round(price * band.value / 100) else band.value end;
        free_ := public.effective_tier(ap.tier, ap.expires_at) = 'free';
        if free_ then fee := fee + s.normal_extra_jpy; end if;
        if fee <> 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (' || case when free_ then 'normal rate' else 'member rate' end || ')', fee, 2); end if;
      else
        perform public.money_log(new_id, 'No fee band fits this price: add the agent fee by hand');
      end if;
    end if;
  end if;
  perform public.money_log(new_id, 'Order made from the won bid');
  return new_id;
end $$;

-- check: every column should say true
select to_regclass('public.dealer_terms') is not null as terms_table,
       not exists (select 1 from pg_policies where tablename = 'bids' and policyname = 'bids_own') as dealers_cannot_read_table,
       (select column_default ilike 'false%' from information_schema.columns where table_name = 'bids' and column_name = 'show_won_price') as hidden_by_default,
       not has_function_privilege('anon', 'public.my_bids()', 'execute') as closed_to_visitors;
