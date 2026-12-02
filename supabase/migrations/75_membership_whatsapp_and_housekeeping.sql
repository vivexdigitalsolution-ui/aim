-- 75: two decisions on the membership
--   1. A dealer with a running PAID plan is never suspended for "no order for N days" (housekeeping).
--      Trial and free-time dealers are still covered by the rule.
--   2. The WhatsApp number dealers are sent to when they want to upgrade is set by staff (Membership > Plan settings),
--      not fixed in the code. Any signed-in person can read it through plan_contact().
-- Safe to run again.

alter table public.membership_settings add column if not exists upgrade_whatsapp text not null default '';

create or replace function public.plan_contact() returns text
language sql stable security definer set search_path = public as $$
  select nullif(upgrade_whatsapp, '') from public.membership_settings where id
$$;
revoke all on function public.plan_contact() from public, anon;
grant execute on function public.plan_contact() to authenticated;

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
    offer_month = sn.offer_month, offer_year = sn.offer_year, offer_places = sn.offer_places, upgrade_whatsapp = sn.upgrade_whatsapp where id;
  return v_changes;
end $$;

revoke all on function public.membership_save_settings(jsonb) from public, anon;
grant execute on function public.membership_save_settings(jsonb) to authenticated;

-- housekeeping: same as before (migration 05), except dealers with a running paid plan are skipped
create or replace function public.housekeeping() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.app_settings; jst_today date := (now() at time zone 'Asia/Tokyo')::date; n_lots int; n_hist int; n_susp int; n_cancel int; n_runs int;
begin
  if auth.uid() is not null and not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.app_settings where id;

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
         suspended_reason = 'No order for ' || s.inactive_suspend_days || ' days'
   where p.role = 'ap_holder' and p.status = 'active'
     and coalesce(p.last_order_at, p.activated_at, p.created_at) < now() - make_interval(days => s.inactive_suspend_days)
     and not exists (select 1 from public.membership_state ms
                      where ms.ap_id = p.id and ms.source = 'paid' and public.effective_tier(p.tier, p.expires_at) <> 'free');
  get diagnostics n_susp = row_count;

  return jsonb_build_object('lots_deleted', n_lots, 'cancelled_bids_cleared', n_cancel, 'history_deleted', n_hist, 'run_logs_deleted', n_runs, 'ap_suspended', n_susp);
end $$;
