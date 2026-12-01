-- 71: the database, not only the screen, decides what each plan may read.   Run in the Japan Auction project > SQL Editor. Safe to run again.
-- Deploy the new AIM and PAW-J Partner apps BEFORE running this.
--
--   1. A paid plan with an end date (profiles.expires_at) counts as Free once that date has passed. No end date = no end.
--   2. Car features (both car tables) and seat colour need Pro (tier 'member') or higher.
--   3. Own buy list needs Business (tier 'partner').
--   4. Free: 3 import calculations a month (Malaysia time) and 2 sourcing requests.

-- session_ok() is the one-device check of migration 72. Until 72 runs it says yes. (Made only if missing, so running 71 again never switches 72 off.)
do $$ begin
  if to_regprocedure('public.session_ok()') is null then
    create function public.session_ok() returns boolean language sql stable as 'select true';
    grant execute on function public.session_ok() to anon, authenticated, service_role;
  end if;
end $$;

-- ── 1. The plan that counts today ──
create or replace function public.effective_tier(p_tier text, p_expires timestamptz) returns text
language sql stable as $$
  select case when p_expires is not null and p_expires <= now() then 'free' else coalesce(p_tier, 'member') end
$$;
grant execute on function public.effective_tier(text, timestamptz) to authenticated;

create or replace function public.tier_at_least(min_tier text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (public.session_ok() and exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'ap_holder' and p.status = 'active'
      and public.tier_rank(public.effective_tier(p.tier, p.expires_at)) >= public.tier_rank(min_tier)))
$$;

-- ── 2a. Bidding cars: the feature tags ──
drop policy if exists lot_features_read on public.lot_features;
-- "(select ...)" makes the database ask once per request instead of once per row
create policy lot_features_read on public.lot_features for select using ((select public.tier_at_least('member')));
-- history price: Pro, or a history subscription that has not ended (the same rule as before, asked once)
alter policy history_ap on public.lot_history using (
  (select public.tier_at_least('member'))
  or (select exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'active' and p.history_until >= current_date) and public.session_ok()));

-- ── 2b. Seat colour and One price features sit inside the car rows, and a database cannot hide one column by plan.
--        So they move to their own protected tables. The scraper still writes the old columns: a trigger moves the value at once.
create table if not exists public.lot_paid (
  lot_id         uuid primary key references public.lots(id) on delete cascade,
  interior_color text
);
create table if not exists public.one_price_paid (
  one_price_id   uuid primary key references public.one_price_lots(id) on delete cascade,
  features       jsonb,
  interior_color text
);
alter table public.lot_paid       enable row level security;
alter table public.one_price_paid enable row level security;
drop policy if exists lot_paid_read on public.lot_paid;
create policy lot_paid_read on public.lot_paid for select to authenticated using ((select public.tier_at_least('member')));
drop policy if exists one_price_paid_read on public.one_price_paid;
create policy one_price_paid_read on public.one_price_paid for select to authenticated using ((select public.tier_at_least('member')));
revoke all on public.lot_paid, public.one_price_paid from anon, authenticated;
grant select on public.lot_paid, public.one_price_paid to authenticated;
grant select, insert, update, delete on public.lot_paid, public.one_price_paid to service_role;

-- off while the values already saved are moved (also makes this file safe to run again)
drop trigger if exists lots_paid_ins on public.lots;
drop trigger if exists lots_paid_interior on public.lots;
drop trigger if exists one_price_paid_ins on public.one_price_lots;
drop trigger if exists one_price_paid_features on public.one_price_lots;
drop trigger if exists one_price_paid_interior on public.one_price_lots;

insert into public.lot_paid (lot_id, interior_color)
  select id, interior_color from public.lots where interior_color is not null
  on conflict (lot_id) do update set interior_color = excluded.interior_color;
update public.lots set interior_color = null where interior_color is not null;

insert into public.one_price_paid (one_price_id, features, interior_color)
  select id, features, interior_color from public.one_price_lots where features is not null or interior_color is not null
  on conflict (one_price_id) do update set features = coalesce(excluded.features, public.one_price_paid.features),
                                           interior_color = coalesce(excluded.interior_color, public.one_price_paid.interior_color);
update public.one_price_lots set features = null, interior_color = null where features is not null or interior_color is not null;

-- the move: NEW holds what the writer sent. Writing null to the column clears the saved value, as before.
create or replace function public.move_lot_paid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.lot_paid (lot_id, interior_color) values (new.id, new.interior_color)
    on conflict (lot_id) do update set interior_color = excluded.interior_color;
  if new.interior_color is not null then update public.lots set interior_color = null where id = new.id; end if;
  return null;
end $$;

create or replace function public.move_one_price_paid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_argv[0] in ('both', 'features') then
    insert into public.one_price_paid (one_price_id, features) values (new.id, new.features)
      on conflict (one_price_id) do update set features = excluded.features;
    if new.features is not null then update public.one_price_lots set features = null where id = new.id; end if;
  end if;
  if tg_argv[0] in ('both', 'interior') then
    insert into public.one_price_paid (one_price_id, interior_color) values (new.id, new.interior_color)
      on conflict (one_price_id) do update set interior_color = excluded.interior_color;
    if new.interior_color is not null then update public.one_price_lots set interior_color = null where id = new.id; end if;
  end if;
  return null;
end $$;

-- pg_trigger_depth() = 0: the trigger's own "set to null" does not run it again
create trigger lots_paid_ins after insert on public.lots
  for each row when (new.interior_color is not null) execute function public.move_lot_paid();
create trigger lots_paid_interior after update of interior_color on public.lots
  for each row when (pg_trigger_depth() = 0) execute function public.move_lot_paid();
create trigger one_price_paid_ins after insert on public.one_price_lots
  for each row when (new.features is not null or new.interior_color is not null) execute function public.move_one_price_paid('both');
create trigger one_price_paid_features after update of features on public.one_price_lots
  for each row when (pg_trigger_depth() = 0) execute function public.move_one_price_paid('features');
create trigger one_price_paid_interior after update of interior_color on public.one_price_lots
  for each row when (pg_trigger_depth() = 0) execute function public.move_one_price_paid('interior');

-- ── 3. Own buy list: Business ──
drop policy if exists buy_lists_own on public.buy_lists;
create policy buy_lists_own on public.buy_lists for all to authenticated
  using (ap_id = auth.uid() and public.tier_at_least('partner'))
  with check (ap_id = auth.uid() and public.tier_at_least('partner'));

-- ── 4a. Free calculator: 3 a month (only replaces the old starting rule; a rule an admin changed is left alone) ──
update public.calculator_limits set period = 'month', uses = 3 where tier = 'free' and period = 'once' and uses = 1;

create or replace function public.calculator_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.profiles; lim public.calculator_limits; used int; since timestamptz;
begin
  select * into p from public.profiles where id = auth.uid();
  if p.id is null or p.status <> 'active' or p.role = 'customer' then return jsonb_build_object('allowed', false, 'reason', 'not available for this account'); end if;
  if p.role in ('admin', 'staff') then return jsonb_build_object('allowed', true, 'left', null, 'period', 'unlimited'); end if;
  select * into lim from public.calculator_limits where tier = public.effective_tier(p.tier, p.expires_at);
  if lim.tier is null or lim.period = 'unlimited' then return jsonb_build_object('allowed', true, 'left', null, 'period', 'unlimited'); end if;
  -- a day or a month starts at midnight in Malaysia
  since := case lim.period
             when 'day'   then date_trunc('day',   now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur'
             when 'month' then date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur'
             else '-infinity'::timestamptz end;
  select count(*) into used from public.calculator_uses where user_id = p.id and created_at >= since;
  return jsonb_build_object('allowed', used < lim.uses, 'left', greatest(lim.uses - used, 0), 'period', lim.period, 'uses', lim.uses);
end $$;

create or replace function public.calculator_use(p_input jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s jsonb;
begin
  -- one at a time per person: many requests sent together cannot all pass the same count
  perform pg_advisory_xact_lock(hashtext('calc:' || coalesce(auth.uid()::text, '')));
  s := public.calculator_status();
  if not (s->>'allowed')::boolean then raise exception 'calculator_limit' using errcode = '42501'; end if;
  if not public.is_staff() then insert into public.calculator_uses (user_id, input) values (auth.uid(), p_input); end if;
  return public.calculator_status();
end $$;

-- ── 4b. Sourcing requests: the same rules, counted on the plan that counts today ──
create or replace function public.sourcing_quota() returns trigger
language plpgsql security definer set search_path = public as $$
declare t text; n int;
begin
  perform pg_advisory_xact_lock(hashtext('sourcing:' || new.ap_id::text));
  select public.effective_tier(tier, expires_at) into t from public.profiles where id = new.ap_id;
  t := coalesce(t, 'free');
  if t = 'free' then
    select count(*) into n from public.sourcing_requests where ap_id = new.ap_id;
    if n >= 2 then raise exception 'The Free plan includes 2 sourcing requests. Upgrade to Member for unlimited requests.' using errcode = 'P0001'; end if;
  end if;
  new.priority := (t = 'partner');
  if new.presold and t <> 'partner' then raise exception 'Pre-sold requests are part of the Partner plan.' using errcode = 'P0001'; end if;
  return new;
end $$;

notify pgrst, 'reload schema';
