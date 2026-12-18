-- 159: feed of the open auction cars for CarzNexus (Japan auction cars page in the CarzNexus Dealer Centre).
--   Run in the Japan Auction project > SQL Editor. Safe to run again.
--   Read only. Only the service key can call these functions (the carznexus-cars edge function holds it), nobody signed in can.
--   Sent out: car facts, photos, the start / one price in JPY, the suggested bid from sold history, features, a saved docket name.
--   NOT sent out: staff names, margins, dealer or order data, costs, anything of AP holders.
--   cn_bid_in = recommended_bid_in without the sign-in check (same steps, same answer).

create or replace function public.cn_bid_in(p_lot_id uuid, p_months int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.lots; v_score text[]; v_code text; v_colour text;
  v_today date := (now() at time zone 'Asia/Tokyo')::date;      -- auction days are Japan days
  v_avg numeric; v_low numeric; v_high numeric; v_n int; v_from int; v_to int; v_months int; v_km boolean; v_col boolean; basis text;
begin
  if p_months is not null and (p_months < 1 or p_months > 60) then return null; end if;
  select * into l from public.lots where id = p_lot_id and my_eligible;
  if l.id is null or l.grade is null or l.model is null or l.mfg_year is null or upper(btrim(l.model)) ~ '(^|\s)(OTHERS?|その他)$' then return null; end if;
  v_score := regexp_match(upper(btrim(l.grade)), '^(\d+(?:\.\d+)?|[A-Z]{1,2}?)\s*([A-D])?$');
  if v_score is null then return null; end if;
  v_code := regexp_replace(regexp_replace(upper(coalesce(l.model_code, '')), '^[0-9A-Z]{2,4}-', ''), '[^A-Z0-9]', '', 'g');
  v_colour := regexp_replace(upper(normalize(coalesce(l.color, ''), NFKC)), '\s+', '', 'g');

  -- QUERY START
  with base as (
    select h.sold_price_jpy as pr, h.auction_date as ad, h.mfg_year as y, h.mileage_km as km, regexp_replace(upper(normalize(coalesce(h.color, ''), NFKC)), '\s+', '', 'g') as colour
      from public.lot_history h
           cross join lateral (select regexp_match(upper(btrim(h.grade)), '^(\d+(?:\.\d+)?|[A-Z]{1,2}?)\s*([A-D])?$') as g) x
     where upper(h.brand) = upper(l.brand) and upper(h.model) = upper(btrim(l.model)) and h.result = 'sold' and h.sold_price_jpy > 0
       and h.mfg_year between l.mfg_year - 1 and l.mfg_year + 1
       and regexp_replace(regexp_replace(upper(coalesce(h.model_code, '')), '^[0-9A-Z]{2,4}-', ''), '[^A-Z0-9]', '', 'g') = v_code
       and x.g[1] = v_score[1] and coalesce(x.g[2], '') = coalesce(v_score[2], '')
  ),
  -- the months asked for, or else the shortest stretch of whole months, counted back from today, that holds a matching sale
  span as (select coalesce(p_months, (select min(k) from generate_series(1, 60) k where exists (select 1 from base b where b.ad >= (v_today - make_interval(months => k))::date))) as months),
  recent as (select b.* from base b, span s where b.ad >= (v_today - make_interval(months => s.months))::date),
  by_year as (select * from recent where y = l.mfg_year or (select count(*) from recent b where b.y = l.mfg_year) < 3),
  km_rule as (select (l.mileage_km is not null and (select count(*) from by_year b where abs(b.km - l.mileage_km) <= 20000) >= 3) as used),
  by_km as (select b.* from by_year b, km_rule r where not r.used or abs(b.km - l.mileage_km) <= 20000),
  colour_rule as (select (v_colour <> '' and (select count(*) from by_km b where b.colour = v_colour) >= 3) as used),
  by_colour as (select b.* from by_km b, colour_rule r where not r.used or b.colour = v_colour)
  select avg(pr), min(pr), max(pr), count(*)::int, min(y)::int, max(y)::int, (select months from span), (select used from km_rule), (select used from colour_rule)
    into v_avg, v_low, v_high, v_n, v_from, v_to, v_months, v_km, v_col
    from by_colour
  -- QUERY END
  ;
  if v_n = 0 or v_avg is null then return null; end if;
  basis := v_n || case when v_n = 1 then ' sale' else ' sales' end || ' · ' || btrim(l.model)
    || ' · ' || case when v_from = v_to then v_from::text else v_from || '–' || v_to end
    || ' · ' || v_score[1] || coalesce(v_score[2], '')
    || case when v_months = 1 then ' · last month' else ' · last ' || v_months || ' months' end
    || case when v_km then ' · similar mileage' else '' end || case when v_col then ' · same colour' else '' end;
  return jsonb_build_object('price_jpy', (ceil(v_avg / 5000) * 5000)::bigint, 'low_jpy', v_low::bigint, 'high_jpy', v_high::bigint, 'sales', v_n, 'months', v_months, 'basis', basis, 'few', v_n <= 2);
end $$;
-- only the two functions below call it
revoke all on function public.cn_bid_in(uuid, int) from public, anon, authenticated;
grant execute on function public.cn_bid_in(uuid, int) to service_role;

-- ── The page of cars ────────────────────────────────────────────────────────────────────────────────────────────
-- p: { kind: 'bid'|'one', q, make, model, year_from, sort: closing|price_asc|price_desc|year_desc|km_asc, feat: [keys], page, per, ids: [uuid] }
create or replace function public.cn_cars(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_kind text := case when p->>'kind' = 'one' then 'one' else 'bid' end;
  v_q text := nullif(lower(btrim(coalesce(p->>'q', ''))), '');
  v_make text := nullif(upper(btrim(coalesce(p->>'make', ''))), '');
  v_model text := nullif(upper(btrim(coalesce(p->>'model', ''))), '');
  v_year int := nullif(p->>'year_from', '')::int; v_yto int := nullif(p->>'year_to', '')::int;
  v_kmf int := nullif(p->>'km_from', '')::int; v_kmt int := nullif(p->>'km_to', '')::int;
  -- every word typed must be found in the make, model, grade or chassis code
  v_qw text[] := coalesce(regexp_split_to_array(nullif(regexp_replace(lower(btrim(coalesce(p->>'q', ''))), '[%_\\]', '', 'g'), ''), '\s+'), '{}');
  v_sort text := coalesce(p->>'sort', 'closing');
  -- the platform a car was read from: uss, tcweb (TAA) or asnet; empty = all
  v_plat text := case when p->>'platform' in ('uss', 'tcweb', 'asnet') then p->>'platform' end;
  v_feat text[] := coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(p->'feat', '[]'::jsonb)) x), '{}');
  v_ids uuid[] := coalesce((select array_agg(x::uuid) from jsonb_array_elements_text(coalesce(p->'ids', '[]'::jsonb)) x), '{}');
  v_per int := least(greatest(coalesce((p->>'per')::int, 24), 1), 48);
  v_page int := greatest(coalesce((p->>'page')::int, 1), 1);
  v_total int; v_rows jsonb;
begin
  create temp table if not exists _cn_page (id uuid, kind text, brand text, model text, trim text, grade text, yr int, mo int, km int, cc int, trans text,
    colour text, venue text, deadline timestamptz, photos jsonb, sheet text, start_jpy numeric, code text, docket_id uuid, equip text, src text) on commit drop;
  truncate _cn_page;
  if v_kind = 'bid' then
    insert into _cn_page
    select l.id, 'bid', l.brand, l.model, null, l.grade, l.mfg_year, l.mfg_month, l.mileage_km, l.engine_cc, l.transmission, l.color, l.venue, l.bid_deadline,
           coalesce(l.photos, '[]'::jsonb), l.sheet_url, l.start_price_jpy, l.model_code,
           coalesce((select c.docket_id from public.lot_costs c where c.lot_id = l.id and c.docket_id is not null),
                    (select d.docket_id from public.lot_docket_decisions d where d.lot_id = l.id and d.status in ('confirmed', 'trusted') and d.docket_id is not null)),
           l.equipment, l.source
      from public.lots l
     where l.bid_deadline > now() and l.my_eligible and l.start_price_jpy > 0
       and (cardinality(v_ids) = 0 or l.id = any(v_ids))
       and (v_plat is null or l.source = v_plat)
       and (v_make is null or upper(l.brand) = v_make)
       and (v_model is null or upper(coalesce(nullif(btrim(l.model_family), ''), split_part(l.model, ' ', 1))) = v_model)
       and (v_year is null or l.mfg_year >= v_year) and (v_yto is null or l.mfg_year <= v_yto)
       and (v_kmf is null or l.mileage_km >= v_kmf) and (v_kmt is null or l.mileage_km <= v_kmt)
       and not exists (select 1 from unnest(v_qw) w where lower(l.brand || ' ' || l.model || ' ' || coalesce(l.grade, '') || ' ' || coalesce(l.model_code, '')) not like '%' || w || '%')
       and not exists (select 1 from unnest(v_feat) k where not exists (select 1 from public.lot_features f where f.lot_id = l.id and f.key = k));
  else
    insert into _cn_page
    select o.id, 'one', o.brand, o.model, o.grade, o.auction_grade, o.mfg_year, null, o.mileage_km, o.engine_cc, o.transmission, o.color, o.venue, o.deadline,
           to_jsonb(coalesce(o.photos, '{}'::text[])), o.sheet_url, o.price_jpy, o.model_code,
           case when o.docket_status in ('confirmed', 'trusted') then o.docket_id end,
           o.equipment, o.source
      from public.one_price_lots o
     where (o.deadline is null or o.deadline > now()) and o.price_jpy > 0
       and (cardinality(v_ids) = 0 or o.id = any(v_ids))
       and (v_plat is null or o.source = v_plat)
       and (v_make is null or upper(o.brand) = v_make) and (v_model is null or upper(o.model) = v_model)
       and (v_year is null or o.mfg_year >= v_year) and (v_yto is null or o.mfg_year <= v_yto)
       and (v_kmf is null or o.mileage_km >= v_kmf) and (v_kmt is null or o.mileage_km <= v_kmt)
       and not exists (select 1 from unnest(v_qw) w where lower(o.brand || ' ' || o.model || ' ' || coalesce(o.grade, '') || ' ' || coalesce(o.auction_grade, '') || ' ' || coalesce(o.model_code, '')) not like '%' || w || '%')
       and cardinality(v_feat) = 0;      -- features are read for bidding cars only
  end if;
  select count(*) into v_total from _cn_page;
  select coalesce(jsonb_agg(r order by ord), '[]'::jsonb) into v_rows from (
    select g.ord,
           jsonb_build_object(
             'id', g.id, 'kind', g.kind, 'brand', g.brand, 'model', g.model, 'trim', g.trim, 'grade', g.grade, 'year', g.yr, 'month', g.mo, 'km', g.km, 'cc', g.cc,
             'transmission', g.trans, 'colour', g.colour, 'venue', g.venue, 'deadline', g.deadline, 'start_jpy', g.start_jpy, 'model_code', g.code,
             'photos', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (select x from jsonb_array_elements(g.photos) x limit 12) s),
             'sheet_url', g.sheet, 'equipment', g.equip, 'platform', g.src,
             'docket', (select jsonb_build_object('brand', d.brand, 'model', d.model, 'cc', d.cc) from public.custom_dockets d where d.id = g.docket_id),
             'bid', case when g.kind = 'bid' then public.cn_bid_in(g.id, null) end,
             'features', case when g.kind = 'bid' then (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'label', f.label, 'source', f.source) order by f.grp, f.label), '[]'::jsonb)
                                                          from public.lot_features f where f.lot_id = g.id) else '[]'::jsonb end
           ) as r
      from (select t.*, row_number() over (order by
               case when v_sort = 'price_asc' then t.start_jpy end asc, case when v_sort = 'price_desc' then t.start_jpy end desc,
               case when v_sort = 'year_desc' then t.yr end desc nulls last, case when v_sort = 'km_asc' then t.km end asc nulls last,
               t.deadline asc nulls last, t.id) as ord
              from _cn_page t) g
     where g.ord > (v_page - 1) * v_per and g.ord <= v_page * v_per
  ) q;
  return jsonb_build_object('total', v_total, 'page', v_page, 'per', v_per, 'rate', public.current_jpy_rate(), 'rows', v_rows);
end $$;
revoke all on function public.cn_cars(jsonb) from public, anon, authenticated;
grant execute on function public.cn_cars(jsonb) to service_role;

-- ── Filter lists: makes, models of a make, the most common features ─────────────────────────────────────────────
create or replace function public.cn_facets(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_kind text := case when p->>'kind' = 'one' then 'one' else 'bid' end; v_make text := nullif(upper(btrim(coalesce(p->>'make', ''))), '');
  v_plat text := case when p->>'platform' in ('uss', 'tcweb', 'asnet') then p->>'platform' end;
begin
  return jsonb_build_object(
    'makes', (select coalesce(jsonb_agg(b order by b), '[]'::jsonb) from (
        select distinct brand as b from public.lots where v_kind = 'bid' and bid_deadline > now() and my_eligible and (v_plat is null or source = v_plat)
        union select distinct brand from public.one_price_lots where v_kind = 'one' and (deadline is null or deadline > now()) and price_jpy > 0 and (v_plat is null or source = v_plat)) x),
    'models', case when v_make is null then '[]'::jsonb else (select coalesce(jsonb_agg(m order by m), '[]'::jsonb) from (
        select distinct coalesce(nullif(btrim(model_family), ''), split_part(model, ' ', 1)) as m from public.lots where v_kind = 'bid' and bid_deadline > now() and my_eligible and (v_plat is null or source = v_plat) and upper(brand) = v_make
        union select distinct model from public.one_price_lots where v_kind = 'one' and (deadline is null or deadline > now()) and price_jpy > 0 and (v_plat is null or source = v_plat) and upper(brand) = v_make) y) end,
    'features', (select coalesce(jsonb_agg(jsonb_build_object('key', k, 'label', lb, 'n', n) order by n desc), '[]'::jsonb) from (
        select f.key as k, min(f.label) as lb, count(*) as n from public.lot_features f join public.lots l on l.id = f.lot_id
         where l.bid_deadline > now() and l.my_eligible and (v_plat is null or l.source = v_plat) group by f.key order by count(*) desc limit 60) z));
end $$;
revoke all on function public.cn_facets(jsonb) from public, anon, authenticated;
grant execute on function public.cn_facets(jsonb) to service_role;

-- ── Sold history: for one car (the last like-for-like sales) or a search (summary, by week, by grade) ──────────────
-- p: { lot_id } or { brand, model, year_min, year_max, grade_min, weeks }
create or replace function public.cn_history(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.lots; v_weeks int := least(greatest(coalesce((p->>'weeks')::int, 12), 1), 52); v_brand text; v_model text; v_ymin int; v_ymax int; v_gmin numeric; v_gmax numeric; v_kmin int; v_kmax int;
  v_sum jsonb; v_week jsonb; v_grade jsonb; v_rows jsonb; v_one boolean := p ? 'lot_id'; v_code text;
begin
  if v_one then
    select * into l from public.lots where id = (p->>'lot_id')::uuid;
    if l.id is null then return null; end if;
    v_brand := l.brand; v_model := btrim(l.model); v_ymin := l.mfg_year - 1; v_ymax := l.mfg_year + 1; v_weeks := 26;
    v_code := regexp_replace(regexp_replace(upper(coalesce(l.model_code, '')), '^[0-9A-Z]{2,4}-', ''), '[^A-Z0-9]', '', 'g');
  else
    v_brand := nullif(upper(btrim(coalesce(p->>'brand', ''))), ''); v_model := nullif(upper(btrim(coalesce(p->>'model', ''))), '');
    v_ymin := nullif(p->>'year_min', '')::int; v_ymax := nullif(p->>'year_max', '')::int; v_gmin := nullif(p->>'grade_min', '')::numeric; v_gmax := nullif(p->>'grade_max', '')::numeric;
    v_kmin := nullif(p->>'km_min', '')::int; v_kmax := nullif(p->>'km_max', '')::int;
  end if;
  create temp table if not exists _cn_h (d date, venue text, brand text, model text, grade text, gn numeric, yr int, km int, res text, pr numeric) on commit drop;
  truncate _cn_h;
  insert into _cn_h
  select h.auction_date, h.venue, h.brand, h.model, h.grade, h.grade_num, h.mfg_year, h.mileage_km, h.result, h.sold_price_jpy from public.lot_history h
   where h.auction_date >= current_date - v_weeks * 7
     and (v_brand is null or upper(h.brand) = upper(v_brand)) and (v_model is null or upper(h.model) = upper(v_model))
     and (v_ymin is null or h.mfg_year >= v_ymin) and (v_ymax is null or h.mfg_year <= v_ymax)
     and (v_gmin is null or h.grade_num >= v_gmin) and (v_gmax is null or h.grade_num <= v_gmax)
     and (v_kmin is null or h.mileage_km >= v_kmin) and (v_kmax is null or h.mileage_km <= v_kmax);
  select jsonb_build_object('rows', count(*), 'sold', count(*) filter (where res = 'sold' and pr > 0),
           'median', percentile_cont(0.5) within group (order by pr) filter (where res = 'sold' and pr > 0),
           'p25', percentile_cont(0.25) within group (order by pr) filter (where res = 'sold' and pr > 0),
           'p75', percentile_cont(0.75) within group (order by pr) filter (where res = 'sold' and pr > 0),
           'min', min(pr) filter (where res = 'sold' and pr > 0), 'max', max(pr) filter (where res = 'sold' and pr > 0),
           'avg', avg(pr) filter (where res = 'sold' and pr > 0)) into v_sum from _cn_h;
  select coalesce(jsonb_agg(w order by w->>'week'), '[]'::jsonb) into v_week from (
    select jsonb_build_object('week', to_char(date_trunc('week', d), 'YYYY-MM-DD'), 'n', count(*), 'avg', round(avg(pr))) as w
      from _cn_h where res = 'sold' and pr > 0 group by date_trunc('week', d)) x;
  select coalesce(jsonb_agg(g order by g->>'grade' desc), '[]'::jsonb) into v_grade from (
    select jsonb_build_object('grade', coalesce(grade, '-'), 'n', count(*), 'avg', round(avg(pr)), 'min', min(pr), 'max', max(pr)) as g
      from _cn_h where res = 'sold' and pr > 0 group by grade) x;
  select coalesce(jsonb_agg(r), '[]'::jsonb) into v_rows from (
    select jsonb_build_object('date', d, 'venue', venue, 'brand', brand, 'model', model, 'grade', grade, 'year', yr, 'km', km, 'result', res, 'price', pr) as r
      from _cn_h order by d desc limit case when v_one then 12 else 100 end) x;
  return jsonb_build_object('summary', v_sum, 'weeks', v_week, 'grades', v_grade, 'rows', v_rows);
end $$;
revoke all on function public.cn_history(jsonb) from public, anon, authenticated;
grant execute on function public.cn_history(jsonb) to service_role;
