-- 161: past auction prices for CarzNexus by period (1-4 months) and the sold cars behind them.
-- Same like-for-like rule as cn_bid_in (migration 159): same model, chassis code, grade and year ±1; mileage and colour narrowing when enough sales.
-- p: { lot_id, months (1-4; empty = the shortest stretch that holds a sale) }
-- returns: { periods: [ {months, price_jpy, low_jpy, high_jpy, sales, basis, few} | {months, sales: 0} ... for 1..4 ], months: <used>, rows: [ {date, venue, year, km, colour, grade, price} ] }
create or replace function public.cn_prices(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.lots; v_score text[]; v_code text; v_colour text; v_today date := (now() at time zone 'Asia/Tokyo')::date;
  v_months int := nullif(p->>'months', '')::int; v_periods jsonb := '[]'::jsonb; v_rows jsonb; k int; r jsonb; v_used int;
begin
  select * into l from public.lots where id = (p->>'lot_id')::uuid and my_eligible;
  if l.id is null then return null; end if;
  for k in 1..4 loop
    r := public.cn_bid_in(l.id, k);
    v_periods := v_periods || coalesce(jsonb_build_object('months', k) || r, jsonb_build_object('months', k, 'sales', 0));
  end loop;
  if v_months is null or v_months < 1 or v_months > 4 then
    r := public.cn_bid_in(l.id, null);
    v_months := coalesce((r->>'months')::int, 1);
  end if;
  v_used := v_months;
  v_score := regexp_match(upper(btrim(coalesce(l.grade, ''))), '^(\d+(?:\.\d+)?|[A-Z]{1,2}?)\s*([A-D])?$');
  if v_score is null or l.mfg_year is null then return jsonb_build_object('periods', v_periods, 'months', v_used, 'rows', '[]'::jsonb); end if;
  v_code := regexp_replace(regexp_replace(upper(coalesce(l.model_code, '')), '^[0-9A-Z]{2,4}-', ''), '[^A-Z0-9]', '', 'g');
  v_colour := regexp_replace(upper(normalize(coalesce(l.color, ''), NFKC)), '\s+', '', 'g');
  with base as (
    select h.sold_price_jpy as pr, h.auction_date as ad, h.venue as venue, h.grade as grade, h.mfg_year as y, h.mileage_km as km, h.color as col0,
           regexp_replace(upper(normalize(coalesce(h.color, ''), NFKC)), '\s+', '', 'g') as colour
      from public.lot_history h
           cross join lateral (select regexp_match(upper(btrim(h.grade)), '^(\d+(?:\.\d+)?|[A-Z]{1,2}?)\s*([A-D])?$') as g) x
     where upper(h.brand) = upper(l.brand) and upper(h.model) = upper(btrim(l.model)) and h.result = 'sold' and h.sold_price_jpy > 0
       and h.mfg_year between l.mfg_year - 1 and l.mfg_year + 1
       and regexp_replace(regexp_replace(upper(coalesce(h.model_code, '')), '^[0-9A-Z]{2,4}-', ''), '[^A-Z0-9]', '', 'g') = v_code
       and x.g[1] = v_score[1] and coalesce(x.g[2], '') = coalesce(v_score[2], '')
  ),
  recent as (select b.* from base b where b.ad >= (v_today - make_interval(months => v_months))::date),
  by_year as (select * from recent where y = l.mfg_year or (select count(*) from recent b where b.y = l.mfg_year) < 3),
  km_rule as (select (l.mileage_km is not null and (select count(*) from by_year b where abs(b.km - l.mileage_km) <= 20000) >= 3) as used),
  by_km as (select b.* from by_year b, km_rule r where not r.used or abs(b.km - l.mileage_km) <= 20000),
  colour_rule as (select (v_colour <> '' and (select count(*) from by_km b where b.colour = v_colour) >= 3) as used),
  by_colour as (select b.* from by_km b, colour_rule r where not r.used or b.colour = v_colour)
  select coalesce(jsonb_agg(jsonb_build_object('date', ad, 'venue', venue, 'year', y, 'km', km, 'colour', col0, 'grade', grade, 'price', pr) order by ad desc, pr desc), '[]'::jsonb)
    into v_rows from (select * from by_colour order by ad desc, pr desc limit 80) z;
  return jsonb_build_object('periods', v_periods, 'months', v_used, 'rows', v_rows);
end $$;
revoke all on function public.cn_prices(jsonb) from public, anon, authenticated;
grant execute on function public.cn_prices(jsonb) to service_role;

-- ── Make and model lists of the sold-price history (the models carry their grade: ALPHARD Z) ──────────────────────
-- p: { brand? } -> { brands: [...], models: [ {model, n} ... ] } from the sold cars of the last 52 weeks.
create or replace function public.cn_history_facets(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_brand text := nullif(upper(btrim(coalesce(p->>'brand', ''))), '');
begin
  return jsonb_build_object(
    'brands', (select coalesce(jsonb_agg(b order by b), '[]'::jsonb) from (
        select distinct upper(btrim(brand)) as b from public.lot_history
         where result = 'sold' and sold_price_jpy > 0 and auction_date >= current_date - 364 and brand is not null and btrim(brand) <> '') x),
    'models', case when v_brand is null then '[]'::jsonb else (select coalesce(jsonb_agg(jsonb_build_object('model', m, 'n', n) order by m), '[]'::jsonb) from (
        select btrim(model) as m, count(*) as n from public.lot_history
         where result = 'sold' and sold_price_jpy > 0 and auction_date >= current_date - 364 and upper(btrim(brand)) = v_brand and model is not null and btrim(model) <> ''
         group by btrim(model) having count(*) >= 3) y) end);
end $$;
revoke all on function public.cn_history_facets(jsonb) from public, anon, authenticated;
grant execute on function public.cn_history_facets(jsonb) to service_role;
