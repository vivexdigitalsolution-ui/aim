-- 89: the extra screens of each version, switched on or off in the hub (Membership > Versions).
--   AIM starts with all of them, Partner with none. The switches decide which screens a dealer is shown; what a plan
--   may open is still enforced by the plan features.
-- Run after 88, in the Japan Auction project > SQL Editor. Safe to run again.

do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'version_settings' and column_name = 'tools') then
    alter table public.version_settings add column tools text[] not null default '{}';
    update public.version_settings set tools = '{today,margin,explorer,history,buylist,preferences,requests,alerts}' where version = 'aim';
  end if;
end $$;

-- saving the version settings (as in 88, plus the tools)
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
    n.tools := array(select f from unnest(array['today', 'margin', 'explorer', 'history', 'buylist', 'preferences', 'requests', 'alerts']) f where f = any (coalesce(n.tools, '{}')));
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
        cars_needed = n.cars_needed, window_months = n.window_months, tools = n.tools, no_car_action = n.no_car_action, inactive_days = n.inactive_days, updated_at = now(), updated_name = v_who where version = k;
    end if;
  end loop;
  return v_changes;
end $$;

revoke all on function public.membership_versions_save(jsonb) from public, anon;
grant execute on function public.membership_versions_save(jsonb) to authenticated;

notify pgrst, 'reload schema';

-- every line should say true
select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'version_settings' and column_name = 'tools') as tools_added,
       (select count(*) = 2 from public.version_settings where tools is not null) as both_versions_have_a_list,
       not has_function_privilege('anon', 'public.membership_versions_save(jsonb)', 'execute') as closed_to_visitors;
