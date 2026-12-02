-- 79: upgrading from a paid plan: the time already paid for but not yet used is credited
--   A dealer on a paid plan (say Pro) moves up (to Business) online, in one step. Business starts today. The unused part of what they
--   paid for Pro (the amount actually paid, launch offer price included) is taken off the Business price. Each payment is credited once.
--   Staff recording an upgrade by hand get the same figure. Free time given by staff has no payment and so no credit.
-- Safe to run again. Run it after 74 to 78.

alter table public.membership_payments add column if not exists credit_amount numeric(10,2) not null default 0;     -- credit taken off this payment (an upgrade)
alter table public.membership_payments add column if not exists credited_at timestamptz;                            -- this payment's unused time was used as credit

-- The unused value of the paid periods of the plan now running: each payment x the share of its period still to come. Used once.
create or replace function public.membership_credit_items(p_ap uuid, p_plan text) returns table (id uuid, credit numeric)
language sql stable security definer set search_path = public as $$
  select p.id, round(p.amount * least(1, greatest(0, extract(epoch from (p.period_to - greatest(p.period_from, now()))) / nullif(extract(epoch from (p.period_to - p.period_from)), 0))), 2)
    from public.membership_payments p
   where p.ap_id = p_ap and p.plan = p_plan and p.cancelled_at is null and p.credited_at is null and p.period_to > now()
$$;
revoke all on function public.membership_credit_items(uuid, text) from public, anon, authenticated;
grant execute on function public.membership_credit_items(uuid, text) to service_role;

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
  v_needs_admin := v_upgrade and not v_trial and not v_sys;      -- an online upgrade is allowed: the unused paid time is credited below                 -- paid time is being replaced: an admin checks what is unused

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
    'tax', public.membership_tax_part(v_expected), 'tax_on', s.tax_on, 'tax_name', s.tax_name, 'tax_rate', s.tax_rate, 'tax_mode', s.tax_mode);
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
    insert into public.membership_payments (ap_id, dealer_name, plan, amount, received_on, method, reference, note, period_from, period_to, launch_offer, recorded_by, recorded_name, tax_amount, tax_rate, tax_name, credit_amount)
    values (v_ap, coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), v_plan, v_amount, v_received, v_method, v_ref, v_note, v_from, v_to, v_offer, auth.uid(), public.membership_actor(),
            v_taxpart, case when s.tax_on then s.tax_rate else 0 end, case when s.tax_on then s.tax_name end, v_credit);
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
revoke all on function public.membership_give(jsonb, boolean) from public, anon;
grant execute on function public.membership_give(jsonb, boolean) to authenticated;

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
    'base', v -> 'base', 'tax', v -> 'tax', 'tax_on', v -> 'tax_on', 'tax_name', v -> 'tax_name', 'tax_rate', v -> 'tax_rate', 'tax_mode', v -> 'tax_mode',
    'upgrade', v -> 'upgrade', 'now_plan', v -> 'now_plan', 'gross', v -> 'gross', 'credit', v -> 'credit', 'credit_exceeds', v -> 'credit_exceeds');
end $$;
revoke all on function public.my_quote(text, text) from public, anon;
grant execute on function public.my_quote(text, text) to authenticated;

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
  if coalesce((v ->> 'credit_exceeds')::boolean, false) then raise exception 'The unused time you already paid for is worth more than this period. Choose a longer period, or ask us on WhatsApp.'; end if;
  if (v ->> 'needs_admin')::boolean then raise exception 'You are on a paid plan that is still running. To move to a higher plan, ask us on WhatsApp.'; end if;
  return jsonb_build_object('amount', v -> 'expected', 'offer', (v ->> 'offer_ok')::boolean, 'name', coalesce(d.company_name, d.contact_name, d.email, 'Dealer'), 'email', d.email);
end $$;
revoke all on function public.online_prepare(uuid, text, text) from public, anon, authenticated;
grant execute on function public.online_prepare(uuid, text, text) to service_role;
