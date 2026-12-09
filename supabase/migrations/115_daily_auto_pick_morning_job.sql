-- 115: the Daily list builds itself every morning at 08:00 Malaysia time, then tells staff to check and publish.
--   Needs migrations 113 and 114. Run in the Japan Auction project > SQL Editor. Safe to run again.
--   No prices are worked out here (no Claude credit, no outside service): the job only picks the models and cars into the Recommend list
--   and sends staff an alert. The prices come up when staff open the Recommend list, as they do now. Staff press Publish and send the link.

alter table public.auto_pick_settings add column if not exists auto_on boolean not null default false;     -- the morning job: off until staff switch it on
alter table public.auto_pick_settings add column if not exists last_auto_at timestamptz;
alter table public.auto_pick_settings add column if not exists last_auto_note text;

-- 1 the build itself, without the staff check (the morning job has no signed-in person). Same steps as before; p_by = who is credited (null = the job).
create or replace function public.auto_pick_build_core(p_model_ids uuid[], p_by uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.auto_pick_settings; ids uuid[]; fid uuid; picked jsonb := '[]'::jsonb; n int; total int := 0; fm public.favourite_models;
begin
  select * into s from public.auto_pick_settings limit 1;
  create temp table if not exists _auto_pool (fav_id uuid, kind text, car_id uuid, km int, yr int) on commit drop;
  truncate _auto_pool;
  insert into _auto_pool select * from public.auto_pick_pool();
  if p_model_ids is null or coalesce(array_length(p_model_ids, 1), 0) = 0 then
    select coalesce(array_agg(x.id), '{}') into ids from (
      select f.id from public.favourite_models f
       where f.active and exists (select 1 from _auto_pool p where p.fav_id = f.id)
       order by (f.last_picked_on is not null and f.last_picked_on < current_date and f.last_picked_on > current_date - s.cooldown_days), random()
       limit s.models_per_day) x;
  else
    ids := p_model_ids;
  end if;
  if coalesce(array_length(ids, 1), 0) = 0 then raise exception 'No favourite model has a car that passes the rules now. Add models, or loosen the rules.'; end if;
  delete from public.recommend_picks where auto;
  delete from public.recommend_picks_one_price where auto;
  foreach fid in array ids loop
    select * into fm from public.favourite_models where id = fid;
    with ranked as (
      select p.kind, p.car_id, row_number() over (order by
          case s.order_by when 'random' then random() else 0 end,
          case s.order_by when 'year' then -coalesce(p.yr, 0) else coalesce(p.km, 999999) end,
          case s.order_by when 'year' then coalesce(p.km, 999999) else -coalesce(p.yr, 0) end) rn
        from _auto_pool p
       where p.fav_id = fid
         and not exists (select 1 from public.recommend_picks r where r.lot_id = p.car_id)
         and not exists (select 1 from public.recommend_picks_one_price r where r.one_price_id = p.car_id)),
    top as (select * from ranked where rn <= s.cars_per_model),
    a as (insert into public.recommend_picks (lot_id, added_by, auto) select car_id, p_by, true from top where kind = 'bid' on conflict do nothing returning 1),
    b as (insert into public.recommend_picks_one_price (one_price_id, added_by, auto) select car_id, p_by, true from top where kind = 'one_price' on conflict do nothing returning 1)
    select count(*) into n from top;
    total := total + n;
    picked := picked || jsonb_build_array(jsonb_build_object('id', fid, 'brand', fm.brand, 'model', fm.model, 'cars', n));
  end loop;
  update public.favourite_models set last_picked_on = current_date where id = any (ids);
  update public.auto_pick_settings set last_run_at = now(), last_run_by = p_by, last_run_models = picked;
  return jsonb_build_object('models', picked, 'cars', total);
end $$;

-- the staff button: the same, after the staff check
create or replace function public.auto_pick_build(p_model_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  return public.auto_pick_build_core(p_model_ids, auth.uid());
end $$;

-- 2 the morning job: build, then alert the people who open the Recommend list. Once a day at most; nothing when the switch is off.
create or replace function public.auto_pick_daily() returns text
language plpgsql security definer set search_path = public as $$
declare s public.auto_pick_settings; r jsonb; v_title text; v_body text; v_day text := to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD'); note text;
begin
  select * into s from public.auto_pick_settings limit 1;
  if not s.auto_on then return 'off'; end if;
  if s.last_auto_at is not null and to_char(s.last_auto_at at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD') = v_day then return 'already ran today'; end if;
  begin
    r := public.auto_pick_build_core(null, null);
    note := (r ->> 'cars') || ' cars, ' || jsonb_array_length(r -> 'models') || ' models';
    v_title := 'Today''s Recommend list is ready';
    v_body := note || ' picked. Open the Recommend list, check the prices, press Publish, then send the link to the AP holders.';
  exception when others then
    note := 'not built: ' || sqlerrm;
    v_title := 'Today''s Recommend list could not be built';
    v_body := sqlerrm || ' Open the Daily list page to add models or loosen the rules.';
  end;
  update public.auto_pick_settings set last_auto_at = now(), last_auto_note = note;
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
  select p.id, 'daily_list', v_title, v_body, case when note like 'not built%' then '/autolist' else '/offer' end, 'daily-list-' || v_day
    from public.profiles p where p.status = 'active' and p.role in ('admin', 'staff', 'manager')
  on conflict do nothing;
  return note;
end $$;

do $$
declare f text;
begin
  foreach f in array array['auto_pick_build_core(uuid[],uuid)', 'auto_pick_daily()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  revoke all on function public.auto_pick_build(uuid[]) from public, anon;
  grant execute on function public.auto_pick_build(uuid[]) to authenticated;
end $$;

-- 3 every day at 00:00 UTC = 08:00 Malaysia time (pg_cron)
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('daily-recommend-list', '0 0 * * *', 'select public.auto_pick_daily()');
  else
    raise warning 'pg_cron is not available: the Daily list can still be built with the button on the Daily list page';
  end if;
end $$;

select auto_on, last_auto_at, exists (select 1 from pg_extension where extname = 'pg_cron') as timed_job_available from public.auto_pick_settings;
