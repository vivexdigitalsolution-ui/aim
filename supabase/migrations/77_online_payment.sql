-- 77: online payment with Billplz (phase 3)
--   * a switch in Plan settings (off until you are ready) and the staff view of online payments
--   * online_payments: one row per bill; payment_events: every message from Billplz, kept once
--   * the online_* functions are for the server only (the payment functions), never for a browser
--   * membership_give can run for an online payment (flag set only inside those functions); an online payment is applied once
--   * my_membership now also says whether online payment is on, shows receipt numbers and any payment still waiting
-- Safe to run again. Run it after 74, 75 and 76.

alter table public.membership_settings add column if not exists online_on boolean not null default false;
alter table public.membership_payments drop constraint if exists membership_payments_method_check;
alter table public.membership_payments add constraint membership_payments_method_check check (method in ('bank', 'cash', 'cheque', 'other', 'online'));

create table if not exists public.online_payments (
  id          uuid primary key default gen_random_uuid(),
  ap_id       uuid not null,
  dealer_name text,
  merchant    text not null,                                   -- which company's Billplz account took it
  plan        text not null check (plan in ('member', 'partner')),
  period      text not null check (period in ('month', 'year')),
  amount      numeric(10,2) not null check (amount > 0),
  offer       boolean not null default false,
  bill_id     text unique,
  bill_url    text,
  status      text not null default 'pending' check (status in ('pending', 'applied', 'review', 'done')),
  error       text,                                            -- why staff must look (status review)
  created_at  timestamptz not null default now(),
  paid_at     timestamptz,
  applied_at  timestamptz,
  payment_id  uuid
);
create index if not exists online_payments_ap_idx on public.online_payments (ap_id, created_at desc);
create index if not exists online_payments_status_idx on public.online_payments (status) where status in ('pending', 'review');

create table if not exists public.payment_events (
  id        bigint generated always as identity primary key,
  bill_id   text,
  event_key text unique,                                       -- the same message arriving twice is kept once
  source    text,
  ok        boolean,
  note      text,
  payload   jsonb,
  at        timestamptz not null default now()
);

alter table public.online_payments enable row level security;
alter table public.payment_events  enable row level security;
drop policy if exists online_payments_read on public.online_payments;
create policy online_payments_read on public.online_payments for select to authenticated using (ap_id = (select auth.uid()) or (select public.is_staff()));
drop policy if exists payment_events_staff on public.payment_events;
create policy payment_events_staff on public.payment_events for select to authenticated using ((select public.is_staff()));
revoke all on public.online_payments, public.payment_events from anon, authenticated;
grant select on public.online_payments, public.payment_events to authenticated;
grant select, insert, update, delete on public.online_payments, public.payment_events to service_role;

-- who is recorded when nobody is signed in (the payment functions)
create or replace function public.membership_actor() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(nullif(btrim(contact_name), ''), nullif(btrim(company_name), ''), email, 'Staff') from public.profiles where id = auth.uid()), 'Online payment')
$$;
revoke all on function public.membership_actor() from public, anon, authenticated;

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
  v_sys boolean := coalesce(current_setting('aim.online', true), '') = 'on';          -- an online payment (set only inside the online_* functions)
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
    if v_method is null or v_method not in ('bank', 'cash', 'cheque', 'other', 'online') then raise exception 'Choose how it was paid'; end if;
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
  sn.upgrade_whatsapp := regexp_replace(coalesce(sn.upgrade_whatsapp, ''), '[^0-9]', '', 'g');
  if char_length(sn.upgrade_whatsapp) > 0 and (char_length(sn.upgrade_whatsapp) < 9 or char_length(sn.upgrade_whatsapp) > 15) then raise exception 'WhatsApp number: 9 to 15 digits with the country code, for example 60123456789'; end if;
  if sn.trial_days is null or sn.offer_month is null or sn.offer_year is null or sn.offer_places is null then raise exception 'Fill in the trial and offer figures'; end if;
  for k in select a.key, a.value as was, b.value as now_is from jsonb_each_text(to_jsonb(so)) a join jsonb_each_text(to_jsonb(sn)) b using (key) where a.value is distinct from b.value loop
    insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', replace(k.key, '_', ' ') || ': ' || k.was || ' → ' || k.now_is);
    v_changes := v_changes + 1;
  end loop;
  update public.membership_settings set trial_on = sn.trial_on, trial_days = sn.trial_days, trial_plan = sn.trial_plan, offer_on = sn.offer_on, offer_plan = sn.offer_plan,
    offer_month = sn.offer_month, offer_year = sn.offer_year, offer_places = sn.offer_places, upgrade_whatsapp = sn.upgrade_whatsapp, online_on = sn.online_on where id;
  return v_changes;
end $$;

revoke all on function public.membership_save_settings(jsonb) from public, anon;
grant execute on function public.membership_save_settings(jsonb) to authenticated;

-- What would this dealer pay online for this plan, and from when? (the checkout summary)
create or replace function public.my_quote(p_plan text, p_period text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; on_ boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_period not in ('month', 'year') then raise exception 'Choose monthly or yearly'; end if;
  perform set_config('aim.online', 'on', true);
  v := public.membership_give(jsonb_build_object('ap', auth.uid(), 'plan', p_plan, 'period', p_period, 'kind', 'paid', 'offer', true), true);
  perform set_config('aim.online', '', true);
  if (v ->> 'needs_admin')::boolean then raise exception 'You are on a paid plan that is still running. To move to a higher plan, ask us on WhatsApp.'; end if;
  select online_on into on_ from public.membership_settings;
  return jsonb_build_object('amount', v -> 'expected', 'offer', (v ->> 'offer_ok')::boolean, 'from', v -> 'from', 'to', v -> 'to', 'starts_now', v -> 'starts_now', 'on_trial', v -> 'on_trial', 'online', coalesce(on_, false));
end $$;
revoke all on function public.my_quote(text, text) from public, anon;
grant execute on function public.my_quote(text, text) to authenticated;

-- ── server only: used by the payment functions with the service key ──
-- Before a bill is made: same sums as my_quote, for this dealer, and refuses when online payment is off.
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
  if (v ->> 'needs_admin')::boolean then raise exception 'You are on a paid plan that is still running. To move to a higher plan, ask us on WhatsApp.'; end if;
  return jsonb_build_object('amount', v -> 'expected', 'offer', (v ->> 'offer_ok')::boolean, 'name', coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), 'email', d.email);
end $$;
revoke all on function public.online_prepare(uuid, text, text) from public, anon, authenticated;
grant execute on function public.online_prepare(uuid, text, text) to service_role;

create or replace function public.online_record(p_ap uuid, p_plan text, p_period text, p_merchant text, p_bill text, p_url text, p_amount numeric, p_offer boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  insert into public.online_payments (ap_id, dealer_name, merchant, plan, period, amount, offer, bill_id, bill_url)
  values (p_ap, (select coalesce(company_name, contact_name, email) from public.profiles where id = p_ap), p_merchant, p_plan, p_period, p_amount, p_offer, p_bill, p_url) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.online_record(uuid, text, text, text, text, text, numeric, boolean) from public, anon, authenticated;
grant execute on function public.online_record(uuid, text, text, text, text, text, numeric, boolean) to service_role;

-- Keep every message from Billplz once. Returns false when this exact message was seen before.
create or replace function public.online_log(p_bill text, p_key text, p_source text, p_ok boolean, p_note text, p_payload jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.payment_events (bill_id, event_key, source, ok, note, payload) values (p_bill, p_key, p_source, p_ok, p_note, p_payload) on conflict (event_key) do nothing;
  get diagnostics n = row_count;
  return n > 0;
end $$;
revoke all on function public.online_log(text, text, text, boolean, text, jsonb) from public, anon, authenticated;
grant execute on function public.online_log(text, text, text, boolean, text, jsonb) to service_role;

-- The bill is paid (Billplz says so, checked by the server). Applies it ONCE. Never throws: a problem becomes status "review" for staff.
create or replace function public.online_apply(p_bill text, p_paid_cents bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.online_payments; q jsonb; v_offer boolean; v_pay uuid; v_to timestamptz;
begin
  perform pg_advisory_xact_lock(hashtext('online:' || coalesce(p_bill, '')));
  select * into o from public.online_payments where bill_id = p_bill for update;
  if o.id is null then return jsonb_build_object('state', 'unknown'); end if;
  if o.status in ('applied', 'done') then return jsonb_build_object('state', 'applied', 'already', true); end if;
  if o.status = 'review' then return jsonb_build_object('state', 'review', 'error', o.error); end if;
  update public.online_payments set paid_at = coalesce(paid_at, now()) where id = o.id;
  if p_paid_cents is distinct from round(o.amount * 100)::bigint then
    update public.online_payments set status = 'review', error = 'The amount paid (RM' || to_char(coalesce(p_paid_cents, 0) / 100.0, 'FM999999990.00') || ') is not the amount of the bill (RM' || to_char(o.amount, 'FM999999990.00') || ')' where id = o.id;
    return jsonb_build_object('state', 'review');
  end if;
  begin
    perform set_config('aim.online', 'on', true);
    q := public.membership_give(jsonb_build_object('ap', o.ap_id, 'plan', o.plan, 'period', o.period, 'kind', 'paid', 'offer', true), true);
    v_offer := o.offer and coalesce((q ->> 'offer_ok')::boolean, false);
    q := public.membership_give(jsonb_build_object('ap', o.ap_id, 'plan', o.plan, 'period', o.period, 'kind', 'paid', 'offer', v_offer, 'amount', o.amount,
           'received_on', (now() at time zone 'Asia/Kuala_Lumpur')::date, 'method', 'online', 'reference', p_bill,
           'note', 'Online payment (Billplz)' || case when o.offer and not v_offer then '. The launch offer was no longer open' else '' end));
    perform set_config('aim.online', '', true);
    select id, period_to into v_pay, v_to from public.membership_payments where ap_id = o.ap_id and reference = p_bill and cancelled_at is null order by recorded_at desc limit 1;
    update public.online_payments set status = 'applied', applied_at = now(), payment_id = v_pay, error = null where id = o.id;
    return jsonb_build_object('state', 'applied', 'to', v_to);
  exception when others then
    update public.online_payments set status = 'review', error = left(sqlerrm, 500) where id = o.id;
    return jsonb_build_object('state', 'review', 'error', left(sqlerrm, 200));
  end;
end $$;
revoke all on function public.online_apply(text, bigint) from public, anon, authenticated;
grant execute on function public.online_apply(text, bigint) to service_role;

-- Staff: a payment in "review" has been sorted out by hand (money received, plan given with Give plan, or refunded)
create or replace function public.online_mark_done(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.online_payments;
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'Write what was done'; end if;
  select * into o from public.online_payments where id = p_id for update;
  if o.id is null or o.status <> 'review' then raise exception 'This payment is not waiting for staff'; end if;
  update public.online_payments set status = 'done', error = coalesce(error, '') || ' | Done: ' || btrim(p_note) where id = p_id;
  insert into public.membership_events (ap_id, actor_name, event, detail) values (o.ap_id, public.membership_actor(), 'online', 'Online payment RM' || to_char(o.amount, 'FM999999990.00') || ' (' || o.bill_id || ') sorted out: ' || btrim(p_note));
end $$;
revoke all on function public.online_mark_done(uuid, text) from public, anon;
grant execute on function public.online_mark_done(uuid, text) to authenticated;

-- what a dealer may see of their own membership (replaces 76)
create or replace function public.my_membership() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'source', (select ms.source from public.membership_state ms where ms.ap_id = auth.uid()),
    'trial_started_at', (select ms.trial_started_at from public.membership_state ms where ms.ap_id = auth.uid()),
    'online', coalesce((select online_on from public.membership_settings), false),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('plan', p.plan, 'amount', p.amount, 'received_on', p.received_on, 'method', p.method,
                                                              'period_from', p.period_from, 'period_to', p.period_to,
                                                              'receipt', case when p.method = 'online' then p.reference end)
                                           order by p.received_on desc, p.recorded_at desc)
                            from public.membership_payments p where p.ap_id = auth.uid() and p.cancelled_at is null), '[]'::jsonb),
    'waiting', coalesce((select jsonb_agg(jsonb_build_object('bill_id', o.bill_id, 'plan', o.plan, 'period', o.period, 'amount', o.amount, 'status', o.status, 'at', o.created_at) order by o.created_at desc)
                           from public.online_payments o where o.ap_id = auth.uid() and (o.status = 'review' or (o.status = 'pending' and o.created_at > now() - interval '30 minutes'))), '[]'::jsonb))
$$;
revoke all on function public.my_membership() from public, anon;
grant execute on function public.my_membership() to authenticated;
