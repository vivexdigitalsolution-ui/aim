-- 66: the recommended price uses recent sales first, and also gives the lowest and highest price (asked 30 Nov 2026).
-- Run AFTER 65, in the Japan Auction project > SQL Editor. Safe to run again.   The same steps as packages/core/src/historyPrice.ts.
--   1. ALWAYS the same: make, the whole model name with its trim, the chassis code and the exact auction score.   (year: 1 either side at most)
--   2. Recent first: the sales of the last 1 month; only when there is none, the last 2 months, then 3, and so on.
--   3. Year: the same year when at least 3.   4. Mileage within 20,000 km when at least 3 remain.   5. The same colour when at least 3 remain.
--   low_jpy / high_jpy: the lowest and highest of the very sales the average is made of.
create or replace function public.recommended_bid(p_lot_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.lots; v_score text[]; v_code text; v_colour text;
  v_today date := (now() at time zone 'Asia/Tokyo')::date;      -- auction days are Japan days
  v_avg numeric; v_low numeric; v_high numeric; v_n int; v_from int; v_to int; v_months int; v_km boolean; v_col boolean; basis text;
begin
  if not (public.is_staff() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'ap_holder' and p.status = 'active')) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into l from public.lots where id = p_lot_id and (my_eligible or public.is_staff());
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
  -- the shortest stretch of whole months, counted back from today, that holds a matching sale
  span as (select min(k) as months from generate_series(1, 60) k where exists (select 1 from base b where b.ad >= (v_today - make_interval(months => k))::date)),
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
revoke all on function public.recommended_bid(uuid) from public, anon;
grant execute on function public.recommended_bid(uuid) to authenticated;
