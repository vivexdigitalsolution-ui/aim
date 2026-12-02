-- 78: tax (off until you need it) and refund records
--   Tax: Plan settings > Tax. While it is OFF nothing changes anywhere. When ON, a dealer pays the price plus the tax ("add") or the
--   price already includes it ("included"); each payment records the tax part; Plans, checkout and My membership show it. Needs the registration number.
--   Refunds: cancelling a payment record can now also record the money returned and the gateway fee kept.
-- Safe to run again. Run it after 74 to 77.

alter table public.membership_settings add column if not exists tax_on boolean not null default false;
alter table public.membership_settings add column if not exists tax_name text not null default 'SST';
alter table public.membership_settings add column if not exists tax_rate numeric(5,2) not null default 8 check (tax_rate >= 0 and tax_rate <= 30);
alter table public.membership_settings add column if not exists tax_mode text not null default 'add' check (tax_mode in ('add', 'included'));
alter table public.membership_settings add column if not exists tax_number text not null default '';

alter table public.membership_payments add column if not exists tax_amount numeric(10,2) not null default 0;
alter table public.membership_payments add column if not exists tax_rate numeric(5,2) not null default 0;
alter table public.membership_payments add column if not exists tax_name text;
alter table public.membership_payments add column if not exists refund_amount numeric(10,2);
alter table public.membership_payments add column if not exists refund_fee numeric(10,2);

-- the price with tax added on top (or the price as it is: tax off, or the price already includes it)
create or replace function public.membership_tax_total(p_base numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select case when s.tax_on and s.tax_mode = 'add' then round(p_base * (1 + s.tax_rate / 100), 2) else p_base end from public.membership_settings s where s.id
$$;
-- how much of an amount paid is tax
create or replace function public.membership_tax_part(p_total numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select case when s.tax_on then round(p_total - p_total / (1 + s.tax_rate / 100), 2) else 0 end from public.membership_settings s where s.id
$$;
revoke all on function public.membership_tax_total(numeric), public.membership_tax_part(numeric) from public, anon, authenticated;
grant execute on function public.membership_tax_total(numeric), public.membership_tax_part(numeric) to service_role;

create or replace function public.membership_give(p jsonb, p_dry boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d public.profiles; st public.membership_state; s public.membership_settings; pl public.plans; cur public.plans;
  v_ap uuid := (p ->> 'ap')::uuid; v_plan text := p ->> 'plan'; v_period text := coalesce(p ->> 'period', 'month'); v_kind text := coalesce(p ->> 'kind', 'paid');
  v_offer boolean := coalesce((p ->> 'offer')::boolean, false); v_end date := nullif(p ->> 'end', '')::date;
  v_amount numeric := nullif(p ->> 'amount', '')::numeric; v_received date := nullif(p ->> 'received_on', '')::date; v_method text := p ->> 'method';
  v_ref text := nullif(btrim(coalesce(p ->> 'reference', '')), ''); v_note text := nullif(btrim(coalesce(p ->> 'note', '')), ''); v_reason text := nullif(btrim(coalesce(p ->> 'reason', '')), '');
  v_now_plan text; v_running boolean; v_trial boolean; v_upgrade boolean; v_needs_admin boolean;
  v_from timestamptz; v_to timestamptz; v_expected numeric; v_used int; v_offer_note text; v_offer_ok boolean := false; v_out jsonb; v_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date; v_base numeric; v_taxpart numeric;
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

  v_base := v_expected;
  v_expected := public.membership_tax_total(v_base);
  v_out := jsonb_build_object('from', v_from, 'to', v_to, 'starts_now', v_from <= now(), 'expected', v_expected,
    'now_plan', v_now_plan, 'now_ends', case when v_running then d.expires_at end, 'on_trial', v_trial, 'upgrade', v_upgrade, 'needs_admin', v_needs_admin,
    'replaces_no_end', v_running and d.expires_at is null,
    'offer_ok', v_offer_ok, 'offer_note', v_offer_note, 'offer_used', v_used, 'offer_places', s.offer_places,
    'base', v_base, 'tax', public.membership_tax_part(v_expected), 'tax_on', s.tax_on, 'tax_name', s.tax_name, 'tax_rate', s.tax_rate, 'tax_mode', s.tax_mode);
  if p_dry then return v_out; end if;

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
    insert into public.membership_payments (ap_id, dealer_name, plan, amount, received_on, method, reference, note, period_from, period_to, launch_offer, recorded_by, recorded_name, tax_amount, tax_rate, tax_name)
    values (v_ap, coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), v_plan, v_amount, v_received, v_method, v_ref, v_note, v_from, v_to, v_offer, auth.uid(), public.membership_actor(),
            v_taxpart, case when s.tax_on then s.tax_rate else 0 end, case when s.tax_on then s.tax_name end);
  end if;
  perform public.membership_set_plan(v_ap, v_plan, v_to);
  insert into public.membership_state as m (ap_id, source, had_plan, offer_taken_at, offer_kind)
  values (v_ap, case v_kind when 'paid' then 'paid' else 'gift' end, true, case when v_offer then now() end, case when v_offer then v_period end)
  on conflict (ap_id) do update set source = excluded.source, had_plan = true,
    offer_taken_at = coalesce(m.offer_taken_at, excluded.offer_taken_at), offer_kind = coalesce(m.offer_kind, excluded.offer_kind);
  insert into public.membership_events (ap_id, actor_name, event, detail) values (v_ap, public.membership_actor(), case v_kind when 'paid' then 'paid' else 'gift' end,
    pl.name || ' until ' || public.membership_day(v_to)
    || case when v_kind = 'paid' then ' · payment RM' || to_char(v_amount, 'FM999999990.00') || case when v_taxpart > 0 then ' (incl. ' || s.tax_name || ' RM' || to_char(v_taxpart, 'FM999999990.00') || ')' else '' end || case when v_offer then ' (launch offer)' else '' end else ' · free: ' || v_reason end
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
  sn.tax_name := btrim(coalesce(sn.tax_name, ''));
  sn.tax_number := btrim(coalesce(sn.tax_number, ''));
  if sn.tax_mode is null or sn.tax_mode not in ('add', 'included') then raise exception 'Tax: choose whether it is added on top or included in the price'; end if;
  if sn.tax_rate is null or sn.tax_rate < 0 or sn.tax_rate > 30 then raise exception 'Tax: the rate is a number from 0 to 30'; end if;
  if char_length(sn.tax_name) = 0 or char_length(sn.tax_name) > 12 then raise exception 'Tax: give it a short name, for example SST'; end if;
  if sn.tax_on and char_length(sn.tax_number) = 0 then raise exception 'Tax: enter the registration number before switching tax on'; end if;
  if sn.trial_days is null or sn.offer_month is null or sn.offer_year is null or sn.offer_places is null then raise exception 'Fill in the trial and offer figures'; end if;
  for k in select a.key, a.value as was, b.value as now_is from jsonb_each_text(to_jsonb(so)) a join jsonb_each_text(to_jsonb(sn)) b using (key) where a.value is distinct from b.value loop
    insert into public.membership_events (actor_name, event, detail) values (v_who, 'settings', replace(k.key, '_', ' ') || ': ' || k.was || ' → ' || k.now_is);
    v_changes := v_changes + 1;
  end loop;
  update public.membership_settings set trial_on = sn.trial_on, trial_days = sn.trial_days, trial_plan = sn.trial_plan, offer_on = sn.offer_on, offer_plan = sn.offer_plan,
    offer_month = sn.offer_month, offer_year = sn.offer_year, offer_places = sn.offer_places, upgrade_whatsapp = sn.upgrade_whatsapp, online_on = sn.online_on,
    tax_on = sn.tax_on, tax_name = sn.tax_name, tax_rate = sn.tax_rate, tax_mode = sn.tax_mode, tax_number = sn.tax_number where id;
  return v_changes;
end $$;

revoke all on function public.membership_save_settings(jsonb) from public, anon;
grant execute on function public.membership_save_settings(jsonb) to authenticated;

-- the cancel function gains two optional arguments: remove the old shape first so the name stays unambiguous
drop function if exists public.membership_cancel_payment(uuid, text, text, date);
create or replace function public.membership_cancel_payment(p_payment uuid, p_reason text, p_action text, p_end date default null, p_refund numeric default null, p_fee numeric default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.membership_payments; d public.profiles; v_to timestamptz; v_effect text;
begin
  if not public.is_admin() then raise exception 'Only an admin can cancel a payment record'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'Write the reason'; end if;
  if p_action is null or p_action not in ('keep', 'date', 'free') then raise exception 'Choose what happens to the plan'; end if;
  select * into m from public.membership_payments where id = p_payment for update;
  if m.id is null then raise exception 'Payment record not found'; end if;
  if m.cancelled_at is not null then raise exception 'This record is already cancelled'; end if;
  if coalesce(p_refund, 0) < 0 or coalesce(p_fee, 0) < 0 then raise exception 'A refund and a fee cannot be below 0'; end if;
  if coalesce(p_refund, 0) + coalesce(p_fee, 0) > m.amount then raise exception 'The refund and the fee kept together cannot be more than the payment (RM%)', to_char(m.amount, 'FM999999990.00'); end if;
  perform pg_advisory_xact_lock(hashtext('membership:' || m.ap_id::text));
  select * into d from public.profiles where id = m.ap_id and role = 'ap_holder' for update;
  update public.membership_payments set cancelled_at = now(), cancelled_name = public.membership_actor(), cancel_reason = btrim(p_reason),
    refund_amount = p_refund, refund_fee = p_fee where id = m.id;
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
    'Cancelled the RM' || to_char(m.amount, 'FM999999990.00') || ' record of ' || to_char(m.received_on, 'FMDD Mon YYYY') || ': ' || btrim(p_reason) || ' · ' || v_effect
    || case when p_refund is not null then ' · refunded RM' || to_char(p_refund, 'FM999999990.00') || case when coalesce(p_fee, 0) > 0 then ', gateway fee kept RM' || to_char(p_fee, 'FM999999990.00') else '' end else '' end);
end $$;
revoke all on function public.membership_cancel_payment(uuid, text, text, date, numeric, numeric) from public, anon;
grant execute on function public.membership_cancel_payment(uuid, text, text, date, numeric, numeric) to authenticated;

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
  return jsonb_build_object('amount', v -> 'expected', 'offer', (v ->> 'offer_ok')::boolean, 'from', v -> 'from', 'to', v -> 'to', 'starts_now', v -> 'starts_now', 'on_trial', v -> 'on_trial', 'online', coalesce(on_, false),
    'base', v -> 'base', 'tax', v -> 'tax', 'tax_on', v -> 'tax_on', 'tax_name', v -> 'tax_name', 'tax_rate', v -> 'tax_rate', 'tax_mode', v -> 'tax_mode');
end $$;
revoke all on function public.my_quote(text, text) from public, anon;
grant execute on function public.my_quote(text, text) to authenticated;

create or replace function public.my_membership() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'source', (select ms.source from public.membership_state ms where ms.ap_id = auth.uid()),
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
revoke all on function public.my_membership() from public, anon;
grant execute on function public.my_membership() to authenticated;
