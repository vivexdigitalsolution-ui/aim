-- 113: the Recommend list builds itself. Staff keep a list of favourite models and a few rules; one press picks the day's models and cars
--   into the Recommend list (bidding and One price cars). Staff then check the prices and publish, as always.
--   Run in the Japan Auction project > SQL Editor. Safe to run again.

-- cars picked by the machine are marked, so they can be replaced next time while staff's own picks stay
alter table public.recommend_picks add column if not exists auto boolean not null default false;
alter table public.recommend_picks_one_price add column if not exists auto boolean not null default false;

-- 1 the favourite models (what Malaysia likes). Brand and model are written as the auction lists them (model = the model family, e.g. ALPHARD).
create table if not exists public.favourite_models (
  id uuid primary key default gen_random_uuid(),
  brand text not null,
  model text not null,
  active boolean not null default true,
  last_picked_on date,
  added_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (brand, model)
);
alter table public.favourite_models enable row level security;
drop policy if exists favourite_models_staff on public.favourite_models;
create policy favourite_models_staff on public.favourite_models for all to authenticated using (public.is_staff()) with check (public.is_staff());

-- 2 the rules: one row. Every number can be changed on the Daily list page.
create table if not exists public.auto_pick_settings (
  id boolean primary key default true check (id),
  models_per_day int not null default 5 check (models_per_day between 1 and 50),
  cars_per_model int not null default 5 check (cars_per_model between 1 and 100),
  max_km int check (max_km is null or max_km >= 0),                          -- null = no limit
  grades text[] not null default array['4.5', '5', '6'],                      -- S, 6, 5, 4.5, 4, 3.5, 3, R, none
  cooldown_days int not null default 3 check (cooldown_days between 0 and 60),
  skip_hours int not null default 6 check (skip_hours between 0 and 168),
  order_by text not null default 'km' check (order_by in ('km', 'year', 'random')),
  kinds text not null default 'both' check (kinds in ('both', 'bid', 'one_price')),
  need_docket boolean not null default true,                                  -- only cars that can be priced at once (docket known)
  last_run_at timestamptz,
  last_run_by uuid,
  last_run_models jsonb not null default '[]'::jsonb
);
insert into public.auto_pick_settings (id) values (true) on conflict (id) do nothing;
alter table public.auto_pick_settings enable row level security;
drop policy if exists auto_pick_settings_staff on public.auto_pick_settings;
create policy auto_pick_settings_staff on public.auto_pick_settings for all to authenticated using (public.is_staff()) with check (public.is_staff());

-- a starting list from the models Malaysia buys most; staff add, switch off or remove as they like
insert into public.favourite_models (brand, model)
select distinct brand, model_family from public.lots
where model_family in ('ALPHARD', 'VELLFIRE', 'HARRIER', 'NOAH', 'VOXY', 'YARIS CROSS', 'VEZEL', 'SERENA', 'LAND CRUISER', 'JIMNY', 'CX-5', 'RAV4')
  and brand in ('TOYOTA', 'HONDA', 'NISSAN', 'SUZUKI', 'MAZDA')
on conflict (brand, model) do nothing;

-- 3 the cars that pass the rules now (staff only: used by the two functions below)
create or replace function public.auto_pick_pool() returns table (fav_id uuid, kind text, car_id uuid, km int, yr int)
language sql stable security definer set search_path = public as $$
  with s as (select * from public.auto_pick_settings limit 1)
  select f.id, 'bid'::text, l.id, l.mileage_km, l.mfg_year
    from public.favourite_models f cross join s
    join public.lots l on l.brand = f.brand and l.model_family = f.model
   where f.active and s.kinds in ('both', 'bid') and l.my_eligible and l.bid_deadline > now() + make_interval(hours => s.skip_hours)
     and (s.max_km is null or l.mileage_km <= s.max_km)
     and coalesce(substring(l.grade from '^[0-9.]+|^S|^R'), 'none') = any (s.grades)
     and (not s.need_docket or exists (select 1 from public.lot_costs c where c.lot_id = l.id and c.duty_myr is not null)
          or exists (select 1 from public.lot_docket_decisions d where d.lot_id = l.id and d.docket_id is not null))
  union all
  select f.id, 'one_price'::text, o.id, o.mileage_km, o.mfg_year
    from public.favourite_models f cross join s
    join public.one_price_lots o on o.brand = f.brand and o.model = f.model
   where f.active and s.kinds in ('both', 'one_price') and not o.needs_review
     and (o.deadline > now() + make_interval(hours => s.skip_hours) or (o.deadline is null and o.source = 'asnet'))
     and (s.max_km is null or o.mileage_km <= s.max_km)
     and coalesce(substring(o.auction_grade from '^[0-9.]+|^S|^R'), 'none') = any (s.grades)
     and (not s.need_docket or o.docket_id is not null or o.duty_myr is not null);
$$;

-- 4 staff: every favourite with its open cars and the cars that pass the rules
create or replace function public.auto_pick_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  return coalesce((
    with pool as (select fav_id, count(*) filter (where kind = 'bid') as pb, count(*) filter (where kind = 'one_price') as po from public.auto_pick_pool() group by fav_id),
    ob as (select brand, model_family, count(*) n from public.lots where my_eligible and bid_deadline > now() group by 1, 2),
    oo as (select brand, model, count(*) n from public.one_price_lots where not needs_review and (deadline > now() or (deadline is null and source = 'asnet')) group by 1, 2)
    select jsonb_agg(jsonb_build_object('id', f.id, 'brand', f.brand, 'model', f.model, 'active', f.active, 'last_picked_on', f.last_picked_on,
        'open_bid', coalesce(ob.n, 0), 'open_op', coalesce(oo.n, 0), 'pass_bid', coalesce(pool.pb, 0), 'pass_op', coalesce(pool.po, 0)) order by f.brand, f.model)
    from public.favourite_models f
    left join pool on pool.fav_id = f.id
    left join ob on ob.brand = f.brand and ob.model_family = f.model
    left join oo on oo.brand = f.brand and oo.model = f.model), '[]'::jsonb);
end $$;

-- 5 staff: build the day's list. Picks the models (or uses the ones given), replaces yesterday's machine picks, keeps staff's own picks.
create or replace function public.auto_pick_build(p_model_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.auto_pick_settings; ids uuid[]; fid uuid; picked jsonb := '[]'::jsonb; n int; total int := 0; fm public.favourite_models;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.auto_pick_settings limit 1;
  create temp table if not exists _auto_pool (fav_id uuid, kind text, car_id uuid, km int, yr int) on commit drop;
  truncate _auto_pool;
  insert into _auto_pool select * from public.auto_pick_pool();
  if p_model_ids is null or coalesce(array_length(p_model_ids, 1), 0) = 0 then
    -- a model picked today by an earlier press may come again; models picked in the last few days wait, but come if there are not enough others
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
    a as (insert into public.recommend_picks (lot_id, added_by, auto) select car_id, auth.uid(), true from top where kind = 'bid' on conflict do nothing returning 1),
    b as (insert into public.recommend_picks_one_price (one_price_id, added_by, auto) select car_id, auth.uid(), true from top where kind = 'one_price' on conflict do nothing returning 1)
    select count(*) into n from top;
    total := total + n;
    picked := picked || jsonb_build_array(jsonb_build_object('id', fid, 'brand', fm.brand, 'model', fm.model, 'cars', n));
  end loop;
  update public.favourite_models set last_picked_on = current_date where id = any (ids);
  update public.auto_pick_settings set last_run_at = now(), last_run_by = auth.uid(), last_run_models = picked;
  return jsonb_build_object('models', picked, 'cars', total);
end $$;

-- 6 staff: take the machine's picks off the Recommend list again
create or replace function public.auto_pick_clear() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  delete from public.recommend_picks where auto;
  get diagnostics n = row_count;
  delete from public.recommend_picks_one_price where auto;
  update public.auto_pick_settings set last_run_models = '[]'::jsonb;
  return n;
end $$;

do $$
declare f text;
begin
  execute 'revoke all on function public.auto_pick_pool() from public, anon, authenticated';
  foreach f in array array['auto_pick_stats()', 'auto_pick_build(uuid[])', 'auto_pick_clear()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

select (select count(*) from public.favourite_models) as favourite_models;
