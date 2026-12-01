-- 74: membership, staff side.   Run after 71 and 72, in the Japan Auction project > SQL Editor. Safe to run again.
-- Deploy the new AIM and PAW-J Partner apps BEFORE running this.
--
--   * Plans (names, prices, features, limits), the trial and the launch offer are data an admin edits in AIM > Membership.
--     The feature ticks are what the database enforces.
--   * A dealer's plan changes only through the functions here, so every change is recorded. profiles.tier / expires_at stay
--     the "plan today" that every other rule reads ('free' | 'member' | 'partner' keep their ids; their names can change).
--   * Payments are recorded by hand. A record is never deleted: an admin cancels it with a reason.
--   * The trial starts by itself at a dealer's first sign-in after approval, once.

-- ── 1. Tables ──
create table if not exists public.plans (
  id             text primary key check (id in ('free', 'member', 'partner')),
  sort           int  not null,
  name           text not null check (btrim(name) <> ''),
  price_month    numeric(10,2) not null default 0 check (price_month >= 0),
  price_year     numeric(10,2) not null default 0 check (price_year >= 0),
  features       text[] not null default '{}',
  sourcing_limit int check (sourcing_limit >= 0),              -- sourcing requests in total; null = no limit
  recommended    boolean not null default false,
  updated_at     timestamptz not null default now()
);
-- the starting values; what each plan can open is the same as before this update. Running again changes nothing an admin saved.
insert into public.plans (id, sort, name, price_month, price_year, features, sourcing_limit, recommended) values
  ('free',    0, 'Free',       0,    0, '{}', 2, false),
  ('member',  1, 'Pro',      199, 1990, '{feature_search,price_history,margin_tools}', null, true),
  ('partner', 2, 'Business', 399, 3990, '{feature_search,price_history,margin_tools,buy_list,priority_requests}', null, false)
on conflict (id) do nothing;

create table if not exists public.membership_settings (
  id           boolean primary key default true check (id),
  trial_on     boolean not null default true,
  trial_days   int     not null default 14 check (trial_days between 1 and 90),
  trial_plan   text    not null default 'member' check (trial_plan in ('member', 'partner')),
  offer_on     boolean not null default true,
  offer_plan   text    not null default 'member' check (offer_plan in ('member', 'partner')),
  offer_month  numeric(10,2) not null default 149 check (offer_month > 0),     -- a month, for the first 12 monthly payments
  offer_year   numeric(10,2) not null default 1490 check (offer_year > 0),     -- or the first year paid at once
  offer_places int     not null default 20 check (offer_places >= 0)
);
insert into public.membership_settings default values on conflict (id) do nothing;

-- what is known about one dealer's membership (the plan itself is on the profile)
create table if not exists public.membership_state (
  ap_id            uuid primary key references public.profiles(id) on delete cascade,
  source           text check (source in ('trial', 'paid', 'gift')),
  had_plan         boolean not null default false,           -- staff have given a plan before: no trial
  trial_started_at timestamptz,
  offer_taken_at   timestamptz,                              -- holds one of the launch offer places
  offer_kind       text check (offer_kind in ('month', 'year'))
);

-- no link to profiles on purpose: money records stay even if an account is removed
create table if not exists public.membership_payments (
  id            uuid primary key default gen_random_uuid(),
  ap_id         uuid not null,
  dealer_name   text not null,
  plan          text not null check (plan in ('member', 'partner')),
  amount        numeric(10,2) not null check (amount > 0),
  received_on   date not null,
  method        text not null check (method in ('bank', 'cash', 'cheque', 'other')),
  reference     text,
  note          text,
  period_from   timestamptz not null,
  period_to     timestamptz not null,
  launch_offer  boolean not null default false,
  recorded_by   uuid, recorded_name text, recorded_at timestamptz not null default now(),
  cancelled_at  timestamptz, cancelled_name text, cancel_reason text
);
create index if not exists membership_payments_ap_idx on public.membership_payments (ap_id, recorded_at desc);

create table if not exists public.membership_events (
  id         bigint generated always as identity primary key,
  ap_id      uuid,                                           -- null: a change to the plan settings
  actor_name text,
  event      text not null,
  detail     text,
  at         timestamptz not null default now()
);
create index if not exists membership_events_ap_idx on public.membership_events (ap_id, at desc);

-- who may read: plans = any signed-in person; the rest = staff. Nobody writes these tables directly.
alter table public.plans               enable row level security;
alter table public.membership_settings enable row level security;
alter table public.membership_state    enable row level security;
alter table public.membership_payments enable row level security;
alter table public.membership_events   enable row level security;
drop policy if exists plans_read on public.plans;
create policy plans_read on public.plans for select to authenticated using (true);
drop policy if exists membership_settings_staff on public.membership_settings;
create policy membership_settings_staff on public.membership_settings for select to authenticated using ((select public.is_staff()));
drop policy if exists membership_state_staff on public.membership_state;
create policy membership_state_staff on public.membership_state for select to authenticated using ((select public.is_staff()));
drop policy if exists membership_payments_staff on public.membership_payments;
create policy membership_payments_staff on public.membership_payments for select to authenticated using ((select public.is_staff()));
drop policy if exists membership_events_staff on public.membership_events;
create policy membership_events_staff on public.membership_events for select to authenticated using ((select public.is_staff()));
revoke all on public.plans, public.membership_settings, public.membership_state, public.membership_payments, public.membership_events from anon, authenticated;
grant select on public.plans, public.membership_settings, public.membership_state, public.membership_payments, public.membership_events to authenticated;
grant select, insert, update, delete on public.plans, public.membership_settings, public.membership_state, public.membership_payments, public.membership_events to service_role;
-- the calculator limits are now saved with the plan settings (so the change is recorded)
drop policy if exists calc_limits_admin on public.calculator_limits;

-- ── 2. The ticks decide what a plan opens ──
create or replace function public.has_feature(p_feature text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or (public.session_ok() and exists (
    select 1 from public.profiles p join public.plans pl on pl.id = public.effective_tier(p.tier, p.expires_at)
    where p.id = auth.uid() and p.role = 'ap_holder' and p.status = 'active' and p_feature = any (pl.features)))
$$;
grant execute on function public.has_feature(text) to anon, authenticated;

drop policy if exists lot_features_read on public.lot_features;
create policy lot_features_read on public.lot_features for select using ((select public.has_feature('feature_search')));
drop policy if exists lot_paid_read on public.lot_paid;
create policy lot_paid_read on public.lot_paid for select to authenticated using ((select public.has_feature('feature_search')));
drop policy if exists one_price_paid_read on public.one_price_paid;
create policy one_price_paid_read on public.one_price_paid for select to authenticated using ((select public.has_feature('feature_search')));
alter policy history_ap on public.lot_history using (
  (select public.has_feature('price_history'))
  or (select exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'active' and p.history_until >= current_date) and public.session_ok()));
drop policy if exists buy_lists_own on public.buy_lists;
create policy buy_lists_own on public.buy_lists for all to authenticated
  using (ap_id = auth.uid() and (select public.has_feature('buy_list')))
  with check (ap_id = auth.uid() and (select public.has_feature('buy_list')));
drop policy if exists market_stats_read on public.market_stats;
create policy market_stats_read on public.market_stats for select using ((select public.has_feature('margin_tools')));
drop policy if exists lot_catalog_read on public.lot_catalog;
create policy lot_catalog_read on public.lot_catalog for select using ((select public.has_feature('margin_tools')));
drop policy if exists catalog_index_read on public.catalog_index;
create policy catalog_index_read on public.catalog_index for select using ((select public.has_feature('margin_tools')));
drop policy if exists market_comps_read on public.market_comps;
create policy market_comps_read on public.market_comps for select using ((select public.has_feature('margin_tools')));

-- as migration 53 left it (the total and its three parts); only the permission check changes
create or replace function public.ap_lot_costs(p_lot_ids uuid[]) returns table (lot_id uuid, fixed_myr numeric, duty_myr numeric, port_myr numeric, inland_myr numeric)
language plpgsql stable security definer set search_path = public as $$
declare v_port numeric; v_inland numeric;
begin
  if not public.has_feature('margin_tools') then raise exception 'This is not part of your plan' using errcode = '42501'; end if;
  select coalesce((select amount from public.calc_presets where preset_key = 'offer_port_myr'), 2500) into v_port;
  select coalesce((select amount from public.calc_presets where preset_key = 'offer_inland_myr'), 250) into v_inland;
  return query
    select c.lot_id, round(c.duty_myr + v_port + v_inland, 0), round(c.duty_myr + v_port + v_inland, 0) - round(v_port, 0) - round(v_inland, 0), round(v_port, 0), round(v_inland, 0)
    from public.lot_costs c join public.lots l on l.id = c.lot_id
    where c.lot_id = any (p_lot_ids) and c.duty_myr is not null and (l.my_eligible or public.is_staff());
end $$;
create or replace function public.ap_jpy_rate() returns numeric
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_feature('margin_tools') then raise exception 'This is not part of your plan' using errcode = '42501'; end if;
  return public.current_jpy_rate();
end $$;

create or replace function public.sourcing_quota() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_plan public.plans; n int;
begin
  perform pg_advisory_xact_lock(hashtext('sourcing:' || new.ap_id::text));
  select pl.* into v_plan from public.profiles p join public.plans pl on pl.id = public.effective_tier(p.tier, p.expires_at) where p.id = new.ap_id;
  if v_plan.id is null then select * into v_plan from public.plans where id = 'free'; end if;
  if v_plan.sourcing_limit is not null then
    select count(*) into n from public.sourcing_requests where ap_id = new.ap_id;
    if n >= v_plan.sourcing_limit then
      raise exception 'The % plan includes % sourcing requests. Upgrade for more.', v_plan.name, v_plan.sourcing_limit using errcode = 'P0001';
    end if;
  end if;
  new.priority := coalesce('priority_requests' = any (v_plan.features), false);
  if new.presold and not new.priority then raise exception 'Pre-sold requests are not part of your plan.' using errcode = 'P0001'; end if;
  return new;
end $$;

-- ── 3. A dealer's plan changes only through this file's functions ──
create or replace function public.profiles_plan_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- the SQL editor and the server key have no auth.uid()
  if new.role = 'ap_holder' and (new.tier is distinct from old.tier or new.expires_at is distinct from old.expires_at)
     and auth.uid() is not null and coalesce(current_setting('aim.membership', true), '') <> 'on' then
    raise exception 'A dealer''s plan is changed in AIM > Membership, so that it is recorded';
  end if;
  return new;
end $$;
drop trigger if exists profiles_plan_guard_trg on public.profiles;
create trigger profiles_plan_guard_trg before update on public.profiles for each row execute function public.profiles_plan_guard();

create or replace function public.membership_set_plan(p_ap uuid, p_tier text, p_expires timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare was text := coalesce(current_setting('auction.system', true), '');
begin
  perform set_config('aim.membership', 'on', true);
  perform set_config('auction.system', 'on', true);          -- also passes the older "dealers change only contact details" guard
  update public.profiles set tier = p_tier, expires_at = p_expires where id = p_ap;
  perform set_config('aim.membership', '', true);
  perform set_config('auction.system', was, true);
end $$;
revoke all on function public.membership_set_plan(uuid, text, timestamptz) from public, anon, authenticated;

create or replace function public.membership_actor() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(btrim(contact_name), ''), nullif(btrim(company_name), ''), email, 'Staff') from public.profiles where id = auth.uid()
$$;
revoke all on function public.membership_actor() from public, anon, authenticated;

create or replace function public.membership_day(t timestamptz) returns text
language sql immutable as $$ select to_char(t at time zone 'Asia/Kuala_Lumpur', 'FMDD Mon YYYY') $$;

-- ── 4. Give or extend a plan.  p_dry = true only works out the dates (the screen shows them before saving). ──
create or replace function public.membership_give(p jsonb, p_dry boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d public.profiles; st public.membership_state; s public.membership_settings; pl public.plans; cur public.plans;
  v_ap uuid := (p ->> 'ap')::uuid; v_plan text := p ->> 'plan'; v_period text := coalesce(p ->> 'period', 'month'); v_kind text := coalesce(p ->> 'kind', 'paid');
  v_offer boolean := coalesce((p ->> 'offer')::boolean, false); v_end date := nullif(p ->> 'end', '')::date;
  v_amount numeric := nullif(p ->> 'amount', '')::numeric; v_received date := nullif(p ->> 'received_on', '')::date; v_method text := p ->> 'method';
  v_ref text := nullif(btrim(coalesce(p ->> 'reference', '')), ''); v_note text := nullif(btrim(coalesce(p ->> 'note', '')), ''); v_reason text := nullif(btrim(coalesce(p ->> 'reason', '')), '');
  v_now_plan text; v_running boolean; v_trial boolean; v_upgrade boolean; v_needs_admin boolean;
  v_from timestamptz; v_to timestamptz; v_expected numeric; v_used int; v_offer_note text; v_offer_ok boolean := false; v_out jsonb; v_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || coalesce(v_ap::text, '')));
  select * into d from public.profiles where id = v_ap and role = 'ap_holder' for update;
  if d.id is null then raise exception 'Dealer not found'; end if;
  if v_plan is null or v_plan not in ('member', 'partner') then raise exception 'Choose the plan'; end if;
  if v_period not in ('month', 'year', 'date') then raise exception 'Choose how long'; end if;
  if v_kind not in ('paid', 'free') then raise exception 'Choose paid or free'; end if;
  select * into pl from public.plans where id = v_plan;
  select * into s from public.membership_settings;
  select * into st from public.membership_state where ap_id = v_ap;

  v_now_plan := public.effective_tier(d.tier, d.expires_at);
  v_running := v_now_plan <> 'free';
  v_trial := v_running and coalesce(st.source = 'trial', false);
  select * into cur from public.plans where id = v_now_plan;
  if v_running and public.tier_rank(v_now_plan) > public.tier_rank(v_plan) then
    raise exception '% is still running. End it first, or give % after it ends.', cur.name, pl.name;
  end if;
  v_upgrade := v_running and public.tier_rank(v_plan) > public.tier_rank(v_now_plan);
  v_needs_admin := v_upgrade and not v_trial;                 -- paid time is being replaced: an admin checks what is unused

  -- the same plan still running (a trial too): the new time is added after it, so nothing is lost. Anything else starts now.
  v_from := case when v_running and v_now_plan = v_plan and d.expires_at is not null then d.expires_at else now() end;
  if v_period = 'month' then v_to := v_from + interval '1 month';
  elsif v_period = 'year' then v_to := v_from + interval '1 year';
  else
    if v_end is null then raise exception 'Choose the end date'; end if;
    v_to := ((v_end + 1)::timestamp at time zone 'Asia/Kuala_Lumpur') - interval '1 second';       -- the whole day, Malaysia time
    if v_to <= greatest(v_from, now()) then raise exception 'The end date must be after %', public.membership_day(greatest(v_from, now())); end if;
  end if;

  -- the launch offer: is it open to this payment?
  select count(*) into v_used from public.membership_state where offer_taken_at is not null;
  if not s.offer_on then v_offer_note := 'The offer is switched off';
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
                     when v_period = 'month' then pl.price_month when v_period = 'year' then pl.price_year end;

  v_out := jsonb_build_object('from', v_from, 'to', v_to, 'starts_now', v_from <= now(), 'expected', v_expected,
    'now_plan', v_now_plan, 'now_ends', case when v_running then d.expires_at end, 'on_trial', v_trial, 'upgrade', v_upgrade, 'needs_admin', v_needs_admin,
    'replaces_no_end', v_running and d.expires_at is null,
    'offer_ok', v_offer_ok, 'offer_note', v_offer_note, 'offer_used', v_used, 'offer_places', s.offer_places);
  if p_dry then return v_out; end if;

  if v_needs_admin and not public.is_admin() then raise exception 'Only an admin can move a dealer to a higher plan while paid time is still running'; end if;
  if v_kind = 'free' then
    if not public.is_admin() then raise exception 'Only an admin can give free time'; end if;
    if v_reason is null then raise exception 'Write the reason for the free time'; end if;
  else
    if v_amount is null or v_amount <= 0 then raise exception 'Enter the amount received'; end if;
    if v_received is null or v_received > v_today then raise exception 'Enter the date the money was received (not a future date)'; end if;
    if v_method is null or v_method not in ('bank', 'cash', 'cheque', 'other') then raise exception 'Choose how it was paid'; end if;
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
    insert into public.membership_payments (ap_id, dealer_name, plan, amount, received_on, method, reference, note, period_from, period_to, launch_offer, recorded_by, recorded_name)
    values (v_ap, coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), v_plan, v_amount, v_received, v_method, v_ref, v_note, v_from, v_to, v_offer, auth.uid(), public.membership_actor());
  end if;
  perform public.membership_set_plan(v_ap, v_plan, v_to);
  insert into public.membership_state as m (ap_id, source, had_plan, offer_taken_at, offer_kind)
  values (v_ap, case v_kind when 'paid' then 'paid' else 'gift' end, true, case when v_offer then now() end, case when v_offer then v_period end)
  on conflict (ap_id) do update set source = excluded.source, had_plan = true,
    offer_taken_at = coalesce(m.offer_taken_at, excluded.offer_taken_at), offer_kind = coalesce(m.offer_kind, excluded.offer_kind);
  insert into public.membership_events (ap_id, actor_name, event, detail) values (v_ap, public.membership_actor(), case v_kind when 'paid' then 'paid' else 'gift' end,
    pl.name || ' until ' || public.membership_day(v_to)
    || case when v_kind = 'paid' then ' · payment RM' || to_char(v_amount, 'FM999999990.00') || case when v_offer then ' (launch offer)' else '' end else ' · free: ' || v_reason end
    || case when v_upgrade then ' · moved up from ' || cur.name || coalesce(' (it ran to ' || public.membership_day(d.expires_at) || ')', '') else '' end
    || coalesce(' · note: ' || v_note, ''));
  return v_out;
end $$;
revoke all on function public.membership_give(jsonb, boolean) from public, anon;
grant execute on function public.membership_give(jsonb, boolean) to authenticated;

-- ── 5. End a plan now (admin) ──
create or replace function public.membership_end(p_ap uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.profiles; v_name text;
begin
  if not public.is_admin() then raise exception 'Only an admin can end a plan'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Write the reason'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || p_ap::text));
  select * into d from public.profiles where id = p_ap and role = 'ap_holder' for update;
  if d.id is null or public.effective_tier(d.tier, d.expires_at) = 'free' then raise exception 'This dealer has no running plan'; end if;
  select name into v_name from public.plans where id = d.tier;
  perform public.membership_set_plan(p_ap, 'free', null);
  insert into public.membership_state (ap_id, source, had_plan) values (p_ap, null, true) on conflict (ap_id) do update set source = null, had_plan = true;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p_ap, public.membership_actor(), 'ended',
    v_name || ' ended' || coalesce(' (it ran to ' || public.membership_day(d.expires_at) || ')', '') || ': ' || btrim(p_reason));
end $$;
revoke all on function public.membership_end(uuid, text) from public, anon;
grant execute on function public.membership_end(uuid, text) to authenticated;

-- ── 6. Cancel a wrong payment record (admin). The admin says what happens to the plan: keep | date | free ──
create or replace function public.membership_cancel_payment(p_payment uuid, p_reason text, p_action text, p_end date default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.membership_payments; d public.profiles; v_to timestamptz; v_effect text;
begin
  if not public.is_admin() then raise exception 'Only an admin can cancel a payment record'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Write the reason'; end if;
  if p_action is null or p_action not in ('keep', 'date', 'free') then raise exception 'Choose what happens to the plan'; end if;
  select * into m from public.membership_payments where id = p_payment for update;
  if m.id is null then raise exception 'Payment record not found'; end if;
  if m.cancelled_at is not null then raise exception 'This record is already cancelled'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || m.ap_id::text));
  select * into d from public.profiles where id = m.ap_id and role = 'ap_holder' for update;
  update public.membership_payments set cancelled_at = now(), cancelled_name = public.membership_actor(), cancel_reason = btrim(p_reason) where id = m.id;
  -- no offer payment left: the launch offer place is free again
  if m.launch_offer and not exists (select 1 from public.membership_payments x where x.ap_id = m.ap_id and x.launch_offer and x.cancelled_at is null) then
    update public.membership_state set offer_taken_at = null, offer_kind = null where ap_id = m.ap_id;
  end if;
  v_effect := 'the plan was left as it is';
  if d.id is not null and p_action = 'date' then
    if p_end is null then raise exception 'Choose the new end date'; end if;
    v_to := ((p_end + 1)::timestamp at time zone 'Asia/Kuala_Lumpur') - interval '1 second';
    perform public.membership_set_plan(m.ap_id, case when d.tier = 'free' then m.plan else d.tier end, v_to);
    v_effect := 'new end date ' || public.membership_day(v_to);
  elsif d.id is not null and p_action = 'free' then
    perform public.membership_set_plan(m.ap_id, 'free', null);
    update public.membership_state set source = null where ap_id = m.ap_id;
    v_effect := 'moved to Free';
  end if;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (m.ap_id, public.membership_actor(), 'payment_cancelled',
    'Cancelled the RM' || to_char(m.amount, 'FM999999990.00') || ' record of ' || to_char(m.received_on, 'FMDD Mon YYYY') || ': ' || btrim(p_reason) || ' · ' || v_effect);
end $$;
revoke all on function public.membership_cancel_payment(uuid, text, text, date) from public, anon;
grant execute on function public.membership_cancel_payment(uuid, text, text, date) to authenticated;

-- ── 7. Save the plan settings (admin). Every changed value is written to the history. ──
create or replace function public.membership_save_settings(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  r jsonb; o public.plans; n public.plans; so public.membership_settings; sn public.membership_settings;
  v_calc int; v_old_calc public.calculator_limits; v_changes int := 0; v_who text := public.membership_actor(); k record;
  v_allowed text[] := array['feature_search', 'price_history', 'margin_tools', 'buy_list', 'priority_requests'];
begin
  if not public.is_admin() then raise exception 'Only an admin can change the plan settings'; end if;
  perform pg_advisory_xact_lock(hashtext('membership:settings'));
  if jsonb_typeof(p -> 'plans') is distinct from 'array' or jsonb_array_length(p -> 'plans') <> 3 then raise exception 'All three plans are needed'; end if;
  if (select count(distinct x ->> 'id') from jsonb_array_elements(p -> 'plans') x where x ->> 'id' in ('free', 'member', 'partner')) <> 3 then raise exception 'All three plans are needed'; end if;
  if (select count(*) from jsonb_array_elements(p -> 'plans') x where (x ->> 'recommended')::boolean and x ->> 'id' <> 'free') <> 1
     or exists (select 1 from jsonb_array_elements(p -> 'plans') x where (x ->> 'recommended')::boolean and x ->> 'id' = 'free') then
    raise exception 'Mark one paid plan as Recommended';
  end if;
  for r in select * from jsonb_array_elements(p -> 'plans') loop
    select * into o from public.plans where id = r ->> 'id';
    n := o;
    n.name := btrim(coalesce(r ->> 'name', ''));
    n.price_month := case when o.id = 'free' then 0 else (r ->> 'price_month')::numeric end;
    n.price_year := case when o.id = 'free' then 0 else (r ->> 'price_year')::numeric end;
    n.features := array(select f from unnest(v_allowed) f where coalesce(r -> 'features', '[]'::jsonb) ? f);
    n.sourcing_limit := nullif(r ->> 'sourcing_limit', '')::int;
    n.recommended := (r ->> 'recommended')::boolean;
    if n.name = '' or char_length(n.name) > 30 then raise exception 'Each plan needs a name of up to 30 letters'; end if;
    if o.id <> 'free' and (n.price_month is null or n.price_month <= 0 or n.price_year is null or n.price_year <= 0) then raise exception 'A paid plan needs a monthly and a yearly price'; end if;
    for k in select * from (values
        ('name', o.name, n.name), ('monthly price', 'RM' || o.price_month, 'RM' || n.price_month), ('yearly price', 'RM' || o.price_year, 'RM' || n.price_year),
        ('features', array_to_string(o.features, ', '), array_to_string(n.features, ', ')),
        ('sourcing requests', coalesce(o.sourcing_limit::text, 'no limit'), coalesce(n.sourcing_limit::text, 'no limit')),
        ('recommended', case when o.recommended then 'yes' else 'no' end, case when n.recommended then 'yes' else 'no' end)) v(what, was, now_is) loop
      if k.was is distinct from k.now_is then
        insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', o.name || ' ' || k.what || ': ' || coalesce(nullif(k.was, ''), 'none') || ' → ' || coalesce(nullif(k.now_is, ''), 'none'));
        v_changes := v_changes + 1;
      end if;
    end loop;
    update public.plans set name = n.name, price_month = n.price_month, price_year = n.price_year, features = n.features, sourcing_limit = n.sourcing_limit, recommended = n.recommended,
      updated_at = case when o is distinct from n then now() else updated_at end where id = o.id;

    -- calculations a month: empty = no limit
    v_calc := nullif(r ->> 'calc_limit', '')::int;
    if v_calc < 0 then raise exception 'A limit cannot be below 0'; end if;
    select * into v_old_calc from public.calculator_limits where tier = o.id;
    if (case when v_old_calc.period = 'unlimited' then null else v_old_calc.uses end) is distinct from v_calc
       or (v_calc is not null and v_old_calc.period is distinct from 'month') then
      insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', n.name || ' calculations: '
        || case when v_old_calc.period = 'unlimited' or v_old_calc.tier is null then 'no limit' else v_old_calc.uses || ' ' || v_old_calc.period end
        || ' → ' || coalesce(v_calc || ' month', 'no limit'));
      v_changes := v_changes + 1;
      insert into public.calculator_limits (tier, period, uses) values (o.id, case when v_calc is null then 'unlimited' else 'month' end, coalesce(v_calc, 0))
        on conflict (tier) do update set period = excluded.period, uses = excluded.uses;
    end if;
  end loop;

  select * into so from public.membership_settings;
  sn := jsonb_populate_record(so, (p -> 'settings') - 'id');
  if sn.trial_days is null or sn.offer_month is null or sn.offer_year is null or sn.offer_places is null then raise exception 'Fill in the trial and offer figures'; end if;
  for k in select a.key, a.value as was, b.value as now_is from jsonb_each_text(to_jsonb(so)) a join jsonb_each_text(to_jsonb(sn)) b using (key) where a.value is distinct from b.value loop
    insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', replace(k.key, '_', ' ') || ': ' || k.was || ' → ' || k.now_is);
    v_changes := v_changes + 1;
  end loop;
  update public.membership_settings set trial_on = sn.trial_on, trial_days = sn.trial_days, trial_plan = sn.trial_plan, offer_on = sn.offer_on, offer_plan = sn.offer_plan,
    offer_month = sn.offer_month, offer_year = sn.offer_year, offer_places = sn.offer_places where id;
  return v_changes;
end $$;
revoke all on function public.membership_save_settings(jsonb) from public, anon;
grant execute on function public.membership_save_settings(jsonb) to authenticated;

-- ── 8. The trial: at the first sign-in after approval (a dealer's sign-in registers its device, update 72), once ──
create or replace function public.start_trial_on_sign_in() returns trigger
language plpgsql security definer set search_path = public as $$
declare s public.membership_settings; p public.profiles; v_to timestamptz; v_name text;
begin
  select * into s from public.membership_settings;
  if not coalesce(s.trial_on, false) then return null; end if;
  select * into p from public.profiles where id = new.user_id;
  -- only a Free dealer who never had a plan (a plan set earlier, even an ended one, leaves tier above Free)
  if p.id is null or p.role <> 'ap_holder' or p.status <> 'active' or coalesce(p.tier, 'member') <> 'free' then return null; end if;
  if exists (select 1 from public.membership_state m where m.ap_id = p.id and (m.had_plan or m.trial_started_at is not null)) then return null; end if;
  if exists (select 1 from public.membership_payments m where m.ap_id = p.id) then return null; end if;
  v_to := now() + make_interval(days => s.trial_days);
  perform public.membership_set_plan(p.id, s.trial_plan, v_to);
  insert into public.membership_state as m (ap_id, source, trial_started_at) values (p.id, 'trial', now())
    on conflict (ap_id) do update set source = 'trial', trial_started_at = now();
  select name into v_name from public.plans where id = s.trial_plan;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (p.id, 'System', 'trial', 'Trial of ' || v_name || ' started at sign-in, until ' || public.membership_day(v_to));
  return null;
exception when others then
  raise warning 'trial not started for %: %', new.user_id, sqlerrm;      -- never stop someone signing in
  return null;
end $$;
drop trigger if exists ap_sessions_trial_ins on public.ap_sessions;
create trigger ap_sessions_trial_ins after insert on public.ap_sessions for each row execute function public.start_trial_on_sign_in();
drop trigger if exists ap_sessions_trial_upd on public.ap_sessions;
create trigger ap_sessions_trial_upd after update on public.ap_sessions for each row when (old.session_id is distinct from new.session_id) execute function public.start_trial_on_sign_in();

notify pgrst, 'reload schema';
