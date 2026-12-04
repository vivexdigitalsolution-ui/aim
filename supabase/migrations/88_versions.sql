-- 88: AIM and Partner versions: one database, two sets of membership rules.
--   Each dealer is 'aim' or 'partner' (set at sign-up by the site, changed by an admin). The rules of each version are data
--   an admin edits in the hub. AIM keeps today's rules. Partner starts as: 2-day trial, then suspended; Pro only, no yearly;
--   first subscription 2 months RM398, then RM199 a month; renewal needs a car bought in the period.
-- Run after 74 to 87, in the Japan Auction project > SQL Editor. Safe to run again.
-- Redeploy the billplz and create-user Edge Functions afterwards.

-- ── 1. The version of each dealer ──
alter table public.profiles add column if not exists app_version text not null default 'aim';
alter table public.profiles drop constraint if exists profiles_app_version_check;
alter table public.profiles add constraint profiles_app_version_check check (app_version in ('aim', 'partner'));

-- ── 2. The rules of each version ──
create table if not exists public.version_settings (
  version           text primary key check (version in ('aim', 'partner')),
  trial_on          boolean,                                     -- aim: empty, the switch in Membership > Plan settings is used
  trial_days        int check (trial_days between 1 and 90),     -- aim: empty, as above
  trial_end         text not null default 'free' check (trial_end in ('free', 'suspend')),
  plans_for_sale    text[] not null default '{member,partner}',
  yearly_on         boolean not null default true,
  first_months      int not null default 1 check (first_months between 1 and 12),
  first_price       numeric(10,2) check (first_price > 0),       -- the whole first period; empty = monthly price x months
  month_price       numeric(10,2) check (month_price > 0),       -- a month after that; empty = the plan's list price
  offer_on          boolean not null default true,               -- may the launch offer be used (the offer itself is in Plan settings)
  renewal_needs_car boolean not null default false,
  cars_needed       int not null default 1 check (cars_needed between 1 and 20),
  window_months     int check (window_months between 1 and 24),  -- empty = the period just ending; else the last N months of it
  no_car_action     text not null default 'suspend' check (no_car_action in ('suspend', 'free')),
  inactive_days     int check (inactive_days between 1 and 365), -- non-paying dealer suspended after no order; empty = the app setting
  updated_at        timestamptz not null default now(),
  updated_name      text
);
insert into public.version_settings (version) values ('aim') on conflict (version) do nothing;
insert into public.version_settings (version, trial_on, trial_days, trial_end, plans_for_sale, yearly_on, first_months, first_price, month_price, offer_on, renewal_needs_car)
  values ('partner', true, 2, 'suspend', '{member}', false, 2, 398, 199, false, true) on conflict (version) do nothing;
alter table public.version_settings enable row level security;
drop policy if exists version_settings_read on public.version_settings;
create policy version_settings_read on public.version_settings for select to authenticated using (true);
revoke all on public.version_settings from anon, authenticated;
grant select on public.version_settings to authenticated;
grant select, insert, update, delete on public.version_settings to service_role;

alter table public.membership_state add column if not exists trial_version text;        -- the rules the trial started under
alter table public.membership_state add column if not exists judged_to timestamptz;     -- this end date has been dealt with: never judged twice
alter table public.membership_state add column if not exists renew_allowed boolean not null default false;   -- an admin allowed one renewal
alter table public.membership_payments add column if not exists app_version text not null default 'aim';     -- the rules the period was paid under

-- end dates that passed before this update are not judged afterwards
insert into public.membership_state as m (ap_id, judged_to)
  select p.id, p.expires_at from public.profiles p where p.role = 'ap_holder' and p.expires_at <= now()
  on conflict (ap_id) do update set judged_to = excluded.judged_to where m.judged_to is null;

-- only an admin function changes a version
create or replace function public.profiles_version_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.app_version is distinct from old.app_version and auth.uid() is not null and coalesce(current_setting('aim.version', true), '') <> 'on' then
    raise exception 'The version is changed by an admin on the dealer''s page, so that it is recorded';
  end if;
  return new;
end $$;
drop trigger if exists profiles_version_guard_trg on public.profiles;
create trigger profiles_version_guard_trg before update on public.profiles for each row execute function public.profiles_version_guard();

-- ── 3. Sign-up: the site the dealer signs up on says the version ──
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, company_name, contact_name, phone, whatsapp, app_version)
  values (new.id, new.email,
          new.raw_user_meta_data ->> 'company_name', new.raw_user_meta_data ->> 'contact_name',
          new.raw_user_meta_data ->> 'phone', new.raw_user_meta_data ->> 'whatsapp',
          case when new.raw_user_meta_data ->> 'app_version' = 'partner' then 'partner' else 'aim' end)
  on conflict (id) do nothing;
  return new;
end $$;

-- ── 4. What a dealer has bought, and whether they may renew ──
-- Cars bought between two moments: a won bid, unless its order was cancelled or the car was resold. A bid only placed does not count.
create or replace function public.membership_cars(p_ap uuid, p_from timestamptz, p_to timestamptz) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.bids b left join public.lots l on l.id = b.lot_id
   where b.ap_id = p_ap and b.status = 'won'
     and coalesce(l.auction_date, (coalesce(b.decided_at, b.created_at) at time zone 'Asia/Kuala_Lumpur')::date)
         between (p_from at time zone 'Asia/Kuala_Lumpur')::date and (p_to at time zone 'Asia/Kuala_Lumpur')::date
     and not exists (select 1 from public.money_orders o where o.bid_id = b.id and o.status in ('cancelled', 'resold'))
$$;
revoke all on function public.membership_cars(uuid, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.membership_renewal(p_ap uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d public.profiles; v public.version_settings; st public.membership_state; m public.membership_payments;
  v_first boolean; v_needs boolean := false; v_from timestamptz; v_cars int; v_met boolean;
begin
  select * into d from public.profiles where id = p_ap;
  if d.id is null then return null; end if;
  select * into v from public.version_settings where version = d.app_version;
  select * into st from public.membership_state where ap_id = p_ap;
  select * into m from public.membership_payments x where x.ap_id = p_ap and x.cancelled_at is null order by x.period_to desc, x.recorded_at desc limit 1;
  v_first := m.id is null;
  if not v_first then
    -- a period paid under rules without the car condition is not judged by it afterwards
    v_needs := coalesce(v.renewal_needs_car, false) and coalesce((select renewal_needs_car from public.version_settings where version = m.app_version), false);
    if v.window_months is not null then v_from := m.period_to - make_interval(months => v.window_months);
    elsif exists (select 1 from public.membership_payments x where x.ap_id = p_ap and x.cancelled_at is null and x.id <> m.id) then v_from := m.period_from;
    else v_from := least(m.period_from, m.recorded_at);        -- the first period: from the day it was paid, even while the trial still ran
    end if;
    v_cars := public.membership_cars(p_ap, v_from, m.period_to);
  end if;
  v_met := not v_needs or coalesce(v_cars, 0) >= v.cars_needed;
  return jsonb_build_object('version', d.app_version, 'first', v_first, 'needs_car', v_needs, 'cars_needed', v.cars_needed, 'cars', coalesce(v_cars, 0),
    'period_from', v_from, 'period_to', m.period_to, 'allowed', coalesce(st.renew_allowed, false), 'met', v_met,
    'can_renew', v_met or coalesce(st.renew_allowed, false), 'no_car_action', v.no_car_action);
end $$;
revoke all on function public.membership_renewal(uuid) from public, anon, authenticated;
grant execute on function public.membership_renewal(uuid) to service_role;

-- ── 5. When a trial or a paid period ends ──
create or replace function public.membership_enforce(p_ap uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r record; d public.profiles; st public.membership_state; v public.version_settings; q jsonb; v_why text; v_was text; n int := 0;
begin
  for r in select p.id from public.profiles p left join public.membership_state m on m.ap_id = p.id
            where p.role = 'ap_holder' and p.expires_at <= now() and (m.judged_to is null or m.judged_to < p.expires_at) and (p_ap is null or p.id = p_ap) loop
    perform pg_advisory_xact_lock(hashtext('membership:' || r.id::text));
    select * into d from public.profiles where id = r.id for update;
    select * into st from public.membership_state where ap_id = r.id;
    continue when d.expires_at is null or d.expires_at > now() or coalesce(st.judged_to >= d.expires_at, false);
    -- a payment on its way: wait for it
    continue when exists (select 1 from public.online_payments o where o.ap_id = r.id and (o.status = 'review' or (o.status = 'pending' and o.created_at > now() - interval '30 minutes')));
    v_why := null;
    if d.status = 'active' then
      if st.source = 'trial' and not exists (select 1 from public.membership_payments x where x.ap_id = r.id and x.cancelled_at is null) then
        select * into v from public.version_settings where version = coalesce(st.trial_version, 'aim');
        if v.trial_end = 'suspend' and d.app_version = v.version then v_why := 'Free trial ended with no subscription'; end if;
      elsif st.source = 'paid' then
        q := public.membership_renewal(r.id);
        if (q ->> 'needs_car')::boolean and not (q ->> 'can_renew')::boolean and q ->> 'no_car_action' = 'suspend' then
          -- a bid for an auction inside the period still has no result: wait up to 2 days for staff to mark it. Only a won bid counts.
          continue when now() < d.expires_at + interval '2 days' and exists (
            select 1 from public.bids b join public.lots l on l.id = b.lot_id
             where b.ap_id = r.id and b.status in ('pending', 'placed')
               and l.auction_date between ((q ->> 'period_from')::timestamptz at time zone 'Asia/Kuala_Lumpur')::date
                                      and ((q ->> 'period_to')::timestamptz at time zone 'Asia/Kuala_Lumpur')::date);
          v_why := 'No car bought in the period ' || public.membership_day((q ->> 'period_from')::timestamptz) || ' to ' || public.membership_day((q ->> 'period_to')::timestamptz);
        end if;
      end if;
    end if;
    insert into public.membership_state as m (ap_id, judged_to) values (r.id, d.expires_at) on conflict (ap_id) do update set judged_to = excluded.judged_to;
    if v_why is not null then
      v_was := coalesce(current_setting('auction.system', true), '');
      perform set_config('auction.system', 'on', true);
      update public.profiles set status = 'suspended', suspended_at = now(), suspended_reason = v_why where id = r.id;
      perform set_config('auction.system', v_was, true);
      insert into public.membership_events (ap_id, actor_name, event, detail) values (r.id, 'System', 'suspended', v_why);
      perform public.notify_staff('membership', 'Dealer suspended: ' || coalesce(d.company_name, d.contact_name, d.email, 'a dealer'), v_why, '/aps', null);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.membership_enforce(uuid) from public, anon, authenticated;
grant execute on function public.membership_enforce(uuid) to service_role;

-- a suspended Partner dealer still reaches their payments and invoices (not a suspension for too many devices)
create or replace function public.membership_held() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'ap_holder' and status = 'suspended' and app_version = 'partner'
                   and coalesce(suspended_reason, '') not like 'Too many devices%')
$$;
revoke all on function public.membership_held() from public;
grant execute on function public.membership_held() to anon, authenticated, service_role;

-- ── 6. The trial and payments follow the version (as before, plus the version rules) ──
create or replace function public.start_trial_on_sign_in() returns trigger
language plpgsql security definer set search_path = public as $$
declare s public.membership_settings; p public.profiles; v public.version_settings; v_to timestamptz; v_name text;
begin
  select * into s from public.membership_settings;
  select * into p from public.profiles where id = new.user_id;
  select * into v from public.version_settings where version = p.app_version;
  if not s.trial_plan = any (v.plans_for_sale) then s.trial_plan := v.plans_for_sale[1]; end if;      -- a version never trials a plan it does not sell
  if not coalesce(v.trial_on, s.trial_on, false) then return null; end if;
  -- only a Free dealer who never had a plan (a plan set earlier, even an ended one, leaves tier above Free)
  if p.id is null or p.role <> 'ap_holder' or p.status <> 'active' or coalesce(p.tier, 'member') <> 'free' then return null; end if;
  if exists (select 1 from public.membership_state m where m.ap_id = p.id and (m.had_plan or m.trial_started_at is not null)) then return null; end if;
  if exists (select 1 from public.membership_payments m where m.ap_id = p.id) then return null; end if;
  v_to := now() + make_interval(days => coalesce(v.trial_days, s.trial_days));
  perform public.membership_set_plan(p.id, s.trial_plan, v_to);
  insert into public.membership_state as m (ap_id, source, trial_started_at, trial_version) values (p.id, 'trial', now(), p.app_version)
    on conflict (ap_id) do update set source = 'trial', trial_started_at = now(), trial_version = p.app_version;
  select name into v_name from public.plans where id = s.trial_plan;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p.id, 'System', 'trial', 'Trial of ' || v_name || ' started at sign-in, until ' || public.membership_day(v_to));
  return null;
exception when others then
  raise warning 'trial not started for %: %', new.user_id, sqlerrm;      -- never stop someone signing in
  return null;
end $$;

create or replace function public.membership_give(p jsonb, p_dry boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d public.profiles; st public.membership_state; s public.membership_settings; pl public.plans; cur public.plans;
  v_ap uuid := (p ->> 'ap')::uuid; v_plan text := p ->> 'plan'; v_period text := coalesce(p ->> 'period', 'month'); v_kind text := coalesce(p ->> 'kind', 'paid');
  v_offer boolean := coalesce((p ->> 'offer')::boolean, false); v_end date := nullif(p ->> 'end', '')::date;
  v_amount numeric := nullif(p ->> 'amount', '')::numeric; v_received date := nullif(p ->> 'received_on', '')::date; v_method text := p ->> 'method';
  v_ref text := nullif(btrim(coalesce(p ->> 'reference', '')), ''); v_note text := nullif(btrim(coalesce(p ->> 'note', '')), ''); v_reason text := nullif(btrim(coalesce(p ->> 'reason', '')), '');
  v_now_plan text; v_running boolean; v_trial boolean; v_upgrade boolean; v_needs_admin boolean;
  v_from timestamptz; v_to timestamptz; v_expected numeric; v_used int; v_offer_note text; v_offer_ok boolean := false; v_out jsonb; v_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date; v_base numeric; v_taxpart numeric; v_gross numeric; v_credit numeric := 0; v_credit_ids uuid[] := '{}';
  v_sys boolean := coalesce(current_setting('aim.online', true), '') = 'on';          -- an online payment (set only inside the online_* functions)
  ver public.version_settings; v_is_first boolean; v_months int := 1; v_month numeric; v_block text; v_renew jsonb; v_vname text;
begin
  if not (v_sys or public.is_staff()) then raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || coalesce(v_ap::text, '')));
  select * into d from public.profiles where id = v_ap and role = 'ap_holder' for update;
  if d.id is null then raise exception 'Dealer not found'; end if;
  if v_plan is null or v_plan not in ('member', 'partner') then raise exception 'Choose the plan'; end if;
  if v_period not in ('month', 'year', 'date') then raise exception 'Choose how long'; end if;
  if v_kind not in ('paid', 'free') then raise exception 'Choose paid or free'; end if;
  select * into pl from public.plans where id = v_plan;
  select * into s from public.membership_settings;
  select * into st from public.membership_state where ap_id = v_ap;
  -- the dealer's version: what may be sold, for how long, and whether they may renew
  select * into ver from public.version_settings where version = d.app_version;
  v_vname := case d.app_version when 'partner' then 'Partner' else 'AIM' end;
  v_is_first := not exists (select 1 from public.membership_payments m where m.ap_id = v_ap and m.cancelled_at is null);
  if v_period = 'month' and v_kind = 'paid' and v_is_first then v_months := ver.first_months; end if;
  if v_kind = 'paid' then
    if not v_plan = any (ver.plans_for_sale) then raise exception '% is not sold on %', pl.name, v_vname; end if;
    if v_period = 'year' and not ver.yearly_on then raise exception 'There is no yearly plan on %', v_vname; end if;
    if v_period = 'date' and (ver.renewal_needs_car or ver.first_months > 1) and not public.is_admin() then raise exception 'Only an admin can set the end date of a paid % plan', v_vname; end if;
    v_renew := public.membership_renewal(v_ap);
    if not (v_renew ->> 'can_renew')::boolean then
      v_block := 'Cannot renew yet: ' || (v_renew ->> 'cars') || ' of ' || (v_renew ->> 'cars_needed') || ' car(s) bought in the period ' || public.membership_day((v_renew ->> 'period_from')::timestamptz)
        || ' to ' || public.membership_day((v_renew ->> 'period_to')::timestamptz);
    end if;
  end if;

  v_now_plan := public.effective_tier(d.tier, d.expires_at);
  v_running := v_now_plan <> 'free';
  v_trial := v_running and coalesce(st.source = 'trial', false);
  select * into cur from public.plans where id = v_now_plan;
  if v_running and public.tier_rank(v_now_plan) > public.tier_rank(v_plan) then
    raise exception '% is still running. End it first, or give % after it ends.', cur.name, pl.name;
  end if;
  v_upgrade := v_running and public.tier_rank(v_plan) > public.tier_rank(v_now_plan);
  v_needs_admin := v_upgrade and not v_trial and not v_sys;      -- an online upgrade is allowed: the unused paid time is credited below                 -- paid time is being replaced: an admin checks what is unused

  -- the same plan still running (a trial too): the new time is added after it, so nothing is lost. Anything else starts now.
  v_from := case when v_running and v_now_plan = v_plan and d.expires_at is not null then d.expires_at else now() end;
  if v_period = 'month' then v_to := v_from + make_interval(months => v_months);
  elsif v_period = 'year' then v_to := v_from + interval '1 year';
  else
    if v_end is null then raise exception 'Choose the end date'; end if;
    v_to := ((v_end + 1)::timestamp at time zone 'Asia/Kuala_Lumpur') - interval '1 second';       -- the whole day, Malaysia time
    if v_to <= greatest(v_from, now()) then raise exception 'The end date must be after %', public.membership_day(greatest(v_from, now())); end if;
  end if;

  -- the launch offer: is it open to this payment?
  select count(*) into v_used from public.membership_state where offer_taken_at is not null;
  if not s.offer_on then v_offer_note := 'The offer is switched off';
  elsif not ver.offer_on then v_offer_note := 'There is no launch offer on ' || v_vname;
  elsif v_plan <> s.offer_plan then v_offer_note := 'The offer is for another plan';
  elsif v_kind <> 'paid' or v_period = 'date' then v_offer_note := 'The offer needs a payment for 1 month or 1 year';
  elsif st.offer_taken_at is null then
    if v_used >= s.offer_places then v_offer_note := 'All ' || s.offer_places || ' places are taken'; else v_offer_ok := true; end if;
  elsif st.offer_kind = 'month' and v_period = 'month'
        and (select count(*) from public.membership_payments m where m.ap_id = v_ap and m.launch_offer and m.cancelled_at is null) < 12 then v_offer_ok := true;
  else v_offer_note := 'This dealer has used their offer';
  end if;
  if v_offer and not v_offer_ok and not p_dry then raise exception 'Launch offer: %', v_offer_note; end if;
  v_expected := case when v_offer and v_offer_ok then (case v_period when 'month' then s.offer_month else s.offer_year end)
                     when v_period = 'month' then
                       case when v_is_first and v_kind = 'paid' then coalesce(ver.first_price, coalesce(ver.month_price, pl.price_month) * v_months)
                            else coalesce(ver.month_price, pl.price_month) end
                     when v_period = 'year' then pl.price_year end;

  v_base := v_expected;
  v_gross := public.membership_tax_total(v_base);
  -- moving up from a paid plan: what was paid for the time not yet used is taken off the new price (the amount actually paid, offer price included)
  if v_upgrade and not v_trial then
    select coalesce(sum(c.credit), 0), coalesce(array_agg(c.id), '{}') into v_credit, v_credit_ids from public.membership_credit_items(v_ap, v_now_plan) c;
  end if;
  v_expected := case when v_gross is null then null else greatest(v_gross - v_credit, 0) end;
  v_out := jsonb_build_object('from', v_from, 'to', v_to, 'starts_now', v_from <= now(), 'expected', v_expected,
    'now_plan', v_now_plan, 'now_ends', case when v_running then d.expires_at end, 'on_trial', v_trial, 'upgrade', v_upgrade, 'needs_admin', v_needs_admin,
    'replaces_no_end', v_running and d.expires_at is null,
    'offer_ok', v_offer_ok, 'offer_note', v_offer_note, 'offer_used', v_used, 'offer_places', s.offer_places,
    'base', v_base, 'gross', v_gross, 'credit', v_credit, 'credit_exceeds', (v_gross is not null and v_credit > 0 and v_expected = 0),
    'tax', public.membership_tax_part(v_expected), 'tax_on', s.tax_on, 'tax_name', s.tax_name, 'tax_rate', s.tax_rate, 'tax_mode', s.tax_mode,
    'version', d.app_version, 'months', v_months, 'first', v_is_first, 'blocked', v_block);
  if p_dry then return v_out; end if;
  if v_block is not null then raise exception '%. An admin can allow one renewal on the dealer''s page.', v_block; end if;

  if v_needs_admin and not public.is_admin() then raise exception 'Only an admin can move a dealer to a higher plan while paid time is still running'; end if;
  if v_kind = 'free' then
    if not public.is_admin() then raise exception 'Only an admin can give free time'; end if;
    if v_reason is null then raise exception 'Write the reason for the free time'; end if;
  else
    if v_amount is null or v_amount <= 0 then raise exception 'Enter the amount received'; end if;
    if v_received is null or v_received > v_today then raise exception 'Enter the date the money was received (not a future date)'; end if;
    if v_method is null or v_method not in ('bank', 'cash', 'cheque', 'other', 'online') or (v_method = 'online' and not v_sys) then raise exception 'Choose how it was paid'; end if;
    if v_method = 'bank' and v_ref is null then raise exception 'Enter the bank reference'; end if;
    if (v_expected is null or v_amount <> v_expected) and v_note is null then raise exception 'The amount is not the list price: write a note to explain'; end if;
    if v_ref is not null and exists (select 1 from public.membership_payments m where m.ap_id = v_ap and m.cancelled_at is null and m.amount = v_amount and lower(m.reference) = lower(v_ref)) then
      raise exception 'A payment with this reference and amount is already recorded for this dealer';
    end if;
  end if;
  if v_offer then perform pg_advisory_xact_lock(hashtext('membership:offer'));       -- two payments at once cannot both take the last place
    if st.offer_taken_at is null and (select count(*) from public.membership_state where offer_taken_at is not null) >= s.offer_places then raise exception 'Launch offer: all places are taken'; end if;
  end if;

  if v_kind = 'paid' then
    v_taxpart := coalesce(public.membership_tax_part(v_amount), 0);
    insert into public.membership_payments (ap_id, dealer_name, plan, amount, received_on, method, reference, note, period_from, period_to, launch_offer, recorded_by, recorded_name, tax_amount, tax_rate, tax_name, credit_amount, app_version)
    values (v_ap, coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), v_plan, v_amount, v_received, v_method, v_ref, v_note, v_from, v_to, v_offer, auth.uid(), public.membership_actor(),
            v_taxpart, case when s.tax_on then s.tax_rate else 0 end, case when s.tax_on then s.tax_name end, v_credit, d.app_version);
    update public.membership_state set renew_allowed = false where ap_id = v_ap;      -- an allowance is used up by one payment
    if v_credit > 0 then update public.membership_payments set credited_at = now() where id = any (v_credit_ids); end if;
  end if;
  perform public.membership_set_plan(v_ap, v_plan, v_to);
  insert into public.membership_state as m (ap_id, source, had_plan, offer_taken_at, offer_kind)
  values (v_ap, case v_kind when 'paid' then 'paid' else 'gift' end, true, case when v_offer then now() end, case when v_offer then v_period end)
  on conflict (ap_id) do update set source = excluded.source, had_plan = true,
    offer_taken_at = coalesce(m.offer_taken_at, excluded.offer_taken_at), offer_kind = coalesce(m.offer_kind, excluded.offer_kind);
  insert into public.membership_events (ap_id, actor_name, event, detail) values (v_ap, public.membership_actor(), case v_kind when 'paid' then 'paid' else 'gift' end,
    pl.name || ' until ' || public.membership_day(v_to)
    || case when v_kind = 'paid' then ' · payment RM' || to_char(v_amount, 'FM999999990.00') || case when v_taxpart > 0 then ' (incl. ' || s.tax_name || ' RM' || to_char(v_taxpart, 'FM999999990.00') || ')' else '' end || case when v_offer then ' (launch offer)' else '' end || case when v_credit > 0 then ' · after a credit of RM' || to_char(v_credit, 'FM999999990.00') || ' for the unused ' || cur.name || ' time' else '' end else ' · free: ' || v_reason end
    || case when v_upgrade then ' · moved up from ' || cur.name || coalesce(' (it ran to ' || public.membership_day(d.expires_at) || ')', '') else '' end
    || coalesce(' · note: ' || v_note, ''));
  return v_out;
end $$;

create or replace function public.my_quote(p_plan text, p_period text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; on_ boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_period not in ('month', 'year') then raise exception 'Choose monthly or yearly'; end if;
  perform set_config('aim.online', 'on', true);
  v := public.membership_give(jsonb_build_object('ap', auth.uid(), 'plan', p_plan, 'period', p_period, 'kind', 'paid', 'offer', true), true);
  perform set_config('aim.online', '', true);
  if v ->> 'blocked' is not null then raise exception '%', v ->> 'blocked'; end if;
  if (v ->> 'needs_admin')::boolean then raise exception 'You are on a paid plan that is still running. To move to a higher plan, ask us on WhatsApp.'; end if;
  select online_on into on_ from public.membership_settings;
  return jsonb_build_object('amount', v -> 'expected', 'offer', (v ->> 'offer_ok')::boolean, 'from', v -> 'from', 'to', v -> 'to', 'starts_now', v -> 'starts_now', 'on_trial', v -> 'on_trial', 'online', coalesce(on_, false),
    'base', v -> 'base', 'tax', v -> 'tax', 'tax_on', v -> 'tax_on', 'tax_name', v -> 'tax_name', 'tax_rate', v -> 'tax_rate', 'tax_mode', v -> 'tax_mode',
    'upgrade', v -> 'upgrade', 'now_plan', v -> 'now_plan', 'gross', v -> 'gross', 'credit', v -> 'credit', 'credit_exceeds', v -> 'credit_exceeds',
    'months', v -> 'months', 'first', v -> 'first');
end $$;

create or replace function public.online_prepare(p_ap uuid, p_plan text, p_period text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; d public.profiles;
begin
  if not coalesce((select online_on from public.membership_settings), false) then raise exception 'Online payment is not open yet. Please ask us on WhatsApp.'; end if;
  select * into d from public.profiles where id = p_ap and role = 'ap_holder' and status = 'active';
  if d.id is null then raise exception 'This account cannot pay online'; end if;
  if p_period not in ('month', 'year') then raise exception 'Choose monthly or yearly'; end if;
  perform set_config('aim.online', 'on', true);
  v := public.membership_give(jsonb_build_object('ap', p_ap, 'plan', p_plan, 'period', p_period, 'kind', 'paid', 'offer', true), true);
  perform set_config('aim.online', '', true);
  if v ->> 'blocked' is not null then raise exception '%', v ->> 'blocked'; end if;
  if coalesce((v ->> 'credit_exceeds')::boolean, false) then raise exception 'The unused time you already paid for is worth more than this period. Choose a longer period, or ask us on WhatsApp.'; end if;
  if (v ->> 'needs_admin')::boolean then raise exception 'You are on a paid plan that is still running. To move to a higher plan, ask us on WhatsApp.'; end if;
  return jsonb_build_object('amount', v -> 'expected', 'months', v -> 'months', 'offer', (v ->> 'offer_ok')::boolean, 'name', coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), 'email', d.email);
end $$;

create or replace function public.my_membership() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'source', (select ms.source from public.membership_state ms where ms.ap_id = auth.uid()),
    'version', (select p.app_version from public.profiles p where p.id = auth.uid()),
    'rules', (select to_jsonb(v) - 'updated_at' - 'updated_name' || jsonb_build_object('trial_on', coalesce(v.trial_on, s.trial_on), 'trial_days', coalesce(v.trial_days, s.trial_days))
                from public.profiles p join public.version_settings v on v.version = p.app_version cross join public.membership_settings s where p.id = auth.uid()),
    'renewal', public.membership_renewal(auth.uid()),
    'held', (select case when public.membership_held() then jsonb_build_object('reason', p.suspended_reason, 'at', p.suspended_at) end from public.profiles p where p.id = auth.uid()),
    'trial_started_at', (select ms.trial_started_at from public.membership_state ms where ms.ap_id = auth.uid()),
    'online', coalesce((select online_on from public.membership_settings), false),
    'tax', (select case when s.tax_on then jsonb_build_object('name', s.tax_name, 'rate', s.tax_rate, 'mode', s.tax_mode) end from public.membership_settings s where s.id),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('plan', p.plan, 'amount', p.amount, 'received_on', p.received_on, 'method', p.method,
                                                              'period_from', p.period_from, 'period_to', p.period_to,
                                                              'receipt', case when p.method = 'online' then p.reference end, 'tax', p.tax_amount, 'tax_name', p.tax_name)
                                           order by p.received_on desc, p.recorded_at desc)
                            from public.membership_payments p where p.ap_id = auth.uid() and p.cancelled_at is null), '[]'::jsonb),
    'waiting', coalesce((select jsonb_agg(jsonb_build_object('bill_id', o.bill_id, 'plan', o.plan, 'period', o.period, 'amount', o.amount, 'status', o.status, 'at', o.created_at) order by o.created_at desc)
                           from public.online_payments o where o.ap_id = auth.uid() and (o.status = 'review' or (o.status = 'pending' and o.created_at > now() - interval '30 minutes'))), '[]'::jsonb))
$$;

-- ── 7. The daily job and sign-in ──
create or replace function public.housekeeping() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.app_settings; jst_today date := (now() at time zone 'Asia/Tokyo')::date; n_lots int; n_hist int; n_susp int; n_cancel int; n_runs int; n_ended int;
begin
  if auth.uid() is not null and not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.app_settings where id;

  n_ended := public.membership_enforce(null);        -- trials and paid periods that ran out

  delete from public.bids b using public.lots l
    where b.lot_id = l.id and l.auction_date < jst_today and b.status = 'cancelled'
      and not exists (select 1 from public.bids o where o.lot_id = l.id and o.status <> 'cancelled');
  get diagnostics n_cancel = row_count;

  delete from public.lots l where l.auction_date < jst_today and not exists (select 1 from public.bids b where b.lot_id = l.id);
  get diagnostics n_lots = row_count;

  delete from public.lot_history where auction_date < jst_today - (s.history_weeks * 7 + 7);
  get diagnostics n_hist = row_count;

  delete from public.scrape_runs where started_at < now() - interval '14 days';
  get diagnostics n_runs = row_count;

  update public.profiles p set status = 'suspended', suspended_at = now(),
         suspended_reason = 'No order for ' || coalesce(v.inactive_days, s.inactive_suspend_days) || ' days'
    from public.version_settings v
   where v.version = p.app_version and p.role = 'ap_holder' and p.status = 'active'
     and coalesce(p.last_order_at, p.activated_at, p.created_at) < now() - make_interval(days => coalesce(v.inactive_days, s.inactive_suspend_days))
     and not exists (select 1 from public.membership_state ms
                      where ms.ap_id = p.id and ms.source = 'paid' and public.effective_tier(p.tier, p.expires_at) <> 'free');
  get diagnostics n_susp = row_count;

  return jsonb_build_object('lots_deleted', n_lots, 'cancelled_bids_cleared', n_cancel, 'history_deleted', n_hist, 'run_logs_deleted', n_runs, 'ap_suspended', n_susp, 'memberships_ended', n_ended);
end $$;

create or replace function public.claim_device(p_device_id text, p_label text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p public.profiles; cur public.ap_sessions; v_sid text := auth.jwt() ->> 'session_id';
  v_max int; v_support text; v_known boolean; v_count int; v_proof boolean; v_same boolean; v_first boolean;
  v_label text := nullif(left(btrim(coalesce(p_label, '')), 120), '');
begin
  if auth.uid() is null then raise exception 'not allowed' using errcode = '42501'; end if;
  -- a trial or period that has just ended is dealt with now, not at the next timed check
  begin
    if public.membership_enforce(auth.uid()) > 0 then return jsonb_build_object('state', 'held'); end if;
  exception when others then raise warning 'membership check failed for %: %', auth.uid(), sqlerrm;      -- never stop someone signing in
  end;
  select * into p from public.profiles where id = auth.uid() for update;      -- one claim at a time for one account
  if p.id is null or p.role <> 'ap_holder' then return jsonb_build_object('state', 'ok'); end if;
  select coalesce(max(max_devices), 5), max(support_contact) into v_max, v_support from public.app_settings;
  if p.status = 'suspended' and p.suspended_reason like 'Too many devices%' then
    return jsonb_build_object('state', 'suspended', 'max', v_max, 'support', v_support);
  end if;
  if p.status <> 'active' then return jsonb_build_object('state', 'ok'); end if;     -- waiting or suspended by staff: nothing to register
  if v_sid is null or p_device_id is null or p_device_id !~ '^[A-Za-z0-9-]{16,80}$' then raise exception 'not allowed' using errcode = '42501'; end if;

  select * into cur from public.ap_sessions where user_id = p.id;
  v_same := coalesce(cur.device_id = p_device_id, false);
  v_first := cur.user_id is null and not exists (select 1 from public.ap_devices d where d.user_id = p.id and d.cleared_at is null);

  if not v_same and not v_first then
    -- proof: this sign-in used an emailed code or link in the last 10 minutes, and AFTER the other device took the account
    select exists (
      select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array' then auth.jwt() -> 'amr' else '[]'::jsonb end) a
      where a ->> 'method' in ('otp', 'magiclink', 'recovery', 'invite', 'email/signup')
        and to_timestamp((a ->> 'timestamp')::double precision) > now() - interval '10 minutes'
        and to_timestamp((a ->> 'timestamp')::double precision) >= coalesce(date_trunc('second', cur.claimed_at), '-infinity'::timestamptz)
    ) into v_proof;
    if not v_proof then return jsonb_build_object('state', 'verify', 'max', v_max); end if;
  end if;

  select exists (select 1 from public.ap_devices d where d.user_id = p.id and d.device_id = p_device_id and d.cleared_at is null) into v_known;
  if not v_known then
    select count(*) into v_count from public.ap_devices d where d.user_id = p.id and d.cleared_at is null;
    insert into public.ap_devices as d (user_id, device_id, label) values (p.id, p_device_id, v_label)
      on conflict (user_id, device_id) do update set label = excluded.label, first_seen_at = now(), last_seen_at = now(), cleared_at = null;
    if v_count >= v_max then
      insert into public.ap_device_events (user_id, device_id, label, event) values (p.id, p_device_id, v_label, 'suspended');
      delete from public.ap_sessions where user_id = p.id;
      perform set_config('auction.system', 'on', true);                       -- lets this function change the account status
      update public.profiles set status = 'suspended', suspended_at = now(),
             suspended_reason = 'Too many devices: used on more than ' || v_max || ' different devices' where id = p.id;
      perform set_config('auction.system', '', true);
      perform public.notify_staff('device_limit', 'Dealer suspended: too many devices',
        coalesce(p.company_name, p.contact_name, p.email, 'A dealer') || ' used more than ' || v_max || ' devices.', '/aps', null);
      return jsonb_build_object('state', 'suspended', 'max', v_max, 'support', v_support);
    end if;
  else
    update public.ap_devices set last_seen_at = now(), label = coalesce(v_label, label) where user_id = p.id and device_id = p_device_id;
  end if;

  if not v_same then
    insert into public.ap_device_events (user_id, device_id, label, event) values (p.id, p_device_id, v_label, case when v_first then 'first_device' else 'switched' end);
  end if;
  insert into public.ap_sessions as s (user_id, session_id, device_id) values (p.id, v_sid, p_device_id)
    on conflict (user_id) do update set session_id = excluded.session_id, device_id = excluded.device_id,
      claimed_at = case when s.session_id = excluded.session_id then s.claimed_at else now() end;
  return jsonb_build_object('state', 'ok', 'max', v_max);
end $$;

-- ── 8. A suspended Partner dealer: payments and invoices only ──
create or replace function public.check_request() returns void
language plpgsql security definer set search_path = public as $$
declare v_path text := coalesce(current_setting('request.path', true), ''); v_method text := coalesce(current_setting('request.method', true), '');
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return; end if;      -- visitors and the scraper's service key
  if public.session_ok() then return; end if;
  -- a sign-in that is not the working one may only register its device, and read its own profile (to show the right page)
  if v_path ~ '/rpc/claim_device$' then return; end if;
  if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
  -- a suspended Partner dealer: only their membership, their payments and invoices, and sending a slip
  if v_path ~ '/rpc/(my_membership|plan_contact|my_money|my_late|money_inv_view|money_slip_submit)$' and public.membership_held() then return; end if;
  if v_path ~ '/plans$' and v_method in ('GET', 'HEAD') and public.membership_held() then return; end if;
  raise sqlstate 'PT403' using message = 'device_not_verified', hint = 'This account is in use on another device.';
end $$;

create or replace function public.my_money() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if not ((public.is_active_ap() and public.session_ok()) or public.membership_held()) then raise exception 'Sign in as a dealer'; end if;
  return jsonb_build_object('today', public.money_today(), 'account', (select jp_account from public.money_settings where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'invoice_no', o.invoice_no, 'car', o.car, 'currency', o.currency, 'status', o.status, 'invoiced_on', o.invoiced_on,
        'deposit_due', o.deposit_due, 'balance_due', o.balance_due, 'eta', o.eta, 'vessel', o.vessel, 'bl_no', o.bl_no,
        'calc', public.money_calc(o.id) - 'refund_due',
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
  if not ((public.is_active_ap() and public.session_ok()) or public.membership_held()) then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', o.no, 'car', o.car, 'amount', c.c -> 'next_amount', 'what', c.c -> 'next_what', 'days', c.c -> 'late_days', 'currency', o.currency))
    from public.money_orders o cross join lateral (select public.money_calc(o.id) c) c
    where o.ap_id = auth.uid() and o.kind = 'dealer' and o.status = 'open' and (c.c ->> 'late_days')::int > 0), '[]');
end $$;

create or replace function public.money_inv_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; c jsonb;
begin
  select * into o from public.money_orders where id = p_id;
  if not (public.is_staff() or (((public.is_active_ap() and public.session_ok()) or public.membership_held()) and o.ap_id = auth.uid())) or o.id is null or o.kind <> 'dealer' then
    raise exception 'Invoice not found'; end if;
  if o.invoiced_on is null then raise exception 'The invoice is not issued yet'; end if;
  if o.invoice_no is null or o.inv_frozen is null then
    raise exception '%', case when public.is_staff() then 'This invoice was issued before the new format. An admin presses "Save invoice details" once to prepare it.' else 'This invoice is being prepared. Please try again later.' end;
  end if;
  c := public.money_calc(o.id);
  return jsonb_build_object('no', o.invoice_no, 'date', o.invoiced_on, 'status', o.status, 'deposit_pct', o.dep_value,
    'deposit_due', o.deposit_due, 'total', c -> 'total', 'deposit', c -> 'deposit',
    'seller', (o.inv_frozen -> 'seller') - 'logo_id' - 'sign_id', 'buyer', o.inv_frozen -> 'buyer', 'car', o.inv_frozen -> 'car',
    'logo', (select data from public.invoice_assets where id = (o.inv_frozen -> 'seller' ->> 'logo_id')::uuid),
    'sign', (select data from public.invoice_assets where id = (o.inv_frozen -> 'seller' ->> 'sign_id')::uuid));
end $$;

create or replace function public.money_slip_submit(p_order uuid, p_amount numeric, p_paid_on date, p_path text, p_sent_myr numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; c jsonb; id_ uuid;
begin
  if not ((public.is_active_ap() and public.session_ok()) or public.membership_held()) then raise exception 'Sign in as a dealer'; end if;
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

create or replace function public.money_can_read(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (((public.is_active_ap() and public.session_ok()) or public.membership_held()) and (
       exists (select 1 from public.money_docs d join public.money_orders o on o.id = d.order_id where d.path = p_path and d.dealer_visible and o.ap_id = auth.uid())
    or exists (select 1 from public.money_payments p join public.money_orders o on o.id = p.order_id where p.slip_path = p_path and p.source = 'dealer' and o.ap_id = auth.uid()))) $$;

create or replace function public.money_can_upload(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (((public.is_active_ap() and public.session_ok()) or public.membership_held()) and split_part(p_path, '/', 1) = auth.uid()::text
    and exists (select 1 from public.money_orders o where o.ap_id = auth.uid() and o.status = 'open' and o.id::text = split_part(p_path, '/', 2))) $$;

-- ── 9. Staff ──
create or replace function public.membership_renewals() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  return coalesce((select jsonb_object_agg(p.id, public.membership_renewal(p.id) || jsonb_build_object('source', m.source,
      'paid_periods', (select count(*) from public.membership_payments x where x.ap_id = p.id and x.cancelled_at is null)))
    from public.profiles p left join public.membership_state m on m.ap_id = p.id where p.role = 'ap_holder'), '{}'::jsonb);
end $$;
revoke all on function public.membership_renewals() from public, anon;
grant execute on function public.membership_renewals() to authenticated;

create or replace function public.membership_set_version(p_ap uuid, p_version text, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare d public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can change a dealer''s version'; end if;
  if p_version is null or p_version not in ('aim', 'partner') then raise exception 'Choose AIM or Partner'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || p_ap::text));
  select * into d from public.profiles where id = p_ap and role = 'ap_holder' for update;
  if d.id is null then raise exception 'Dealer not found'; end if;
  if d.app_version = p_version then return; end if;
  perform set_config('aim.version', 'on', true);
  update public.profiles set app_version = p_version where id = p_ap;
  perform set_config('aim.version', '', true);
  if d.expires_at <= now() then
    insert into public.membership_state as m (ap_id, judged_to) values (p_ap, d.expires_at) on conflict (ap_id) do update set judged_to = excluded.judged_to;
  end if;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p_ap, public.membership_actor(), 'version',
    'Version: ' || case d.app_version when 'aim' then 'AIM' else 'Partner' end || ' → ' || case p_version when 'aim' then 'AIM' else 'Partner' end || coalesce(' · ' || nullif(btrim(p_reason), ''), ''));
end $$;
revoke all on function public.membership_set_version(uuid, text, text) from public, anon;
grant execute on function public.membership_set_version(uuid, text, text) to authenticated;

create or replace function public.membership_allow_renewal(p_ap uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin can allow a renewal'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Write the reason'; end if;
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Dealer not found'; end if;
  insert into public.membership_state as m (ap_id, renew_allowed) values (p_ap, true) on conflict (ap_id) do update set renew_allowed = true;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p_ap, public.membership_actor(), 'allow_renewal', 'One renewal allowed: ' || btrim(p_reason));
end $$;
revoke all on function public.membership_allow_renewal(uuid, text) from public, anon;
grant execute on function public.membership_allow_renewal(uuid, text) to authenticated;

create or replace function public.membership_reactivate(p_ap uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can reactivate from here'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Write the reason'; end if;
  select * into d from public.profiles where id = p_ap and role = 'ap_holder' for update;
  if d.id is null or d.status <> 'suspended' then raise exception 'This account is not suspended'; end if;
  update public.profiles set status = 'active' where id = p_ap;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p_ap, public.membership_actor(), 'reactivated', 'Reactivated: ' || btrim(p_reason));
end $$;
revoke all on function public.membership_reactivate(uuid, text) from public, anon;
grant execute on function public.membership_reactivate(uuid, text) to authenticated;

-- both versions at once: { aim: {...}, partner: {...} }. Every changed value is written to the history.
create or replace function public.membership_versions_save(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare k text; o public.version_settings; n public.version_settings; r record; s public.membership_settings; x jsonb; v_changes int := 0; v_who text := public.membership_actor(); v_on boolean; v_days int;
begin
  if not public.is_admin() then raise exception 'Only an admin can change the version settings'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:settings'));
  foreach k in array array['aim', 'partner'] loop
    x := p -> k;
    if x is null then continue; end if;
    select * into o from public.version_settings where version = k;
    n := jsonb_populate_record(o, x - 'version' - 'updated_at' - 'updated_name');
    n.plans_for_sale := array(select f from unnest(array['member', 'partner']) f where f = any (n.plans_for_sale));
    if cardinality(n.plans_for_sale) = 0 then raise exception 'Sell at least one plan'; end if;
    if n.trial_end is null or n.yearly_on is null or n.first_months is null or n.offer_on is null or n.renewal_needs_car is null or n.cars_needed is null or n.no_car_action is null then
      raise exception 'Fill in every setting';
    end if;
    if k = 'aim' then
      -- AIM's trial switch and days stay where Membership > Plan settings keeps them
      select * into s from public.membership_settings;
      v_on := coalesce((x ->> 'trial_on')::boolean, s.trial_on); v_days := coalesce((x ->> 'trial_days')::int, s.trial_days);
      if v_on is distinct from s.trial_on or v_days is distinct from s.trial_days then
        update public.membership_settings set trial_on = v_on, trial_days = v_days where id;
        insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', 'AIM trial: ' || case when s.trial_on then s.trial_days || ' days' else 'off' end || ' → ' || case when v_on then v_days || ' days' else 'off' end);
        v_changes := v_changes + 1;
      end if;
      n.trial_on := null; n.trial_days := null;
    elsif n.trial_on is null or n.trial_days is null then raise exception 'Fill in the Partner trial';
    end if;
    for r in select a.key, a.value as was, b.value as now_is from jsonb_each_text(to_jsonb(o) - 'updated_at' - 'updated_name') a join jsonb_each_text(to_jsonb(n)) b using (key) where a.value is distinct from b.value loop
      insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', case k when 'aim' then 'AIM ' else 'Partner ' end || replace(r.key, '_', ' ') || ': ' || coalesce(r.was, 'none') || ' → ' || coalesce(r.now_is, 'none'));
      v_changes := v_changes + 1;
    end loop;
    if o is distinct from n then
      update public.version_settings set trial_on = n.trial_on, trial_days = n.trial_days, trial_end = n.trial_end, plans_for_sale = n.plans_for_sale, yearly_on = n.yearly_on,
        first_months = n.first_months, first_price = n.first_price, month_price = n.month_price, offer_on = n.offer_on, renewal_needs_car = n.renewal_needs_car,
        cars_needed = n.cars_needed, window_months = n.window_months, no_car_action = n.no_car_action, inactive_days = n.inactive_days, updated_at = now(), updated_name = v_who where version = k;
    end if;
  end loop;
  return v_changes;
end $$;
revoke all on function public.membership_versions_save(jsonb) from public, anon;
grant execute on function public.membership_versions_save(jsonb) to authenticated;

-- ── 10. The timed check, every 5 minutes (pg_cron), so a trial ends on time even when the office computer is off ──
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('membership-check', '*/5 * * * *', 'select public.membership_enforce(null)');
  else
    raise warning 'pg_cron is not available: ended trials are dealt with at sign-in and by the daily job only';
  end if;
end $$;

notify pgrst, 'reload schema';

-- every line should say true
select (select count(*) = 2 from public.version_settings) as two_versions,
       (select trial_days = 2 and trial_end = 'suspend' and first_months = 2 and first_price = 398 and not yearly_on from public.version_settings where version = 'partner') as partner_rules,
       (select count(*) = 0 from public.profiles where app_version is null) as every_account_has_a_version,
       not has_function_privilege('anon', 'public.membership_enforce(uuid)', 'execute') and not has_function_privilege('authenticated', 'public.membership_enforce(uuid)', 'execute') as check_not_callable_from_a_browser,
       exists (select 1 from pg_extension where extname = 'pg_cron') as timed_check_on;
