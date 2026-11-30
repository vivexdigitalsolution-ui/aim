-- 67: the car page lets the user choose how far back the sales go: 1, 2, 3 or 4 months (asked 30 Nov 2026).
-- Run AFTER 66, in the Japan Auction project > SQL Editor. Safe to run again.   The same steps as packages/core/src/historyPrice.ts.
--   recommended_bid_in(car, months)   months = null: the shortest period that holds a matching sale (as before); a number: exactly that period
--   recommended_bid(car)              unchanged answer: the cars page cards use it
--   recommended_bid_periods(car)      the car page: "auto" and the periods "1" to "4" in one answer
create or replace function public.recommended_bid_in(p_lot_id uuid, p_months int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.lots; v_score text[]; v_code text; v_colour text;
  v_today date := (now() at time zone 'Asia/Tokyo')::date;      -- auction days are Japan days
  v_avg numeric; v_low numeric; v_high numeric; v_n int; v_from int; v_to int; v_months int; v_km boolean; v_col boolean; basis text;
begin
  if not (public.is_staff() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'ap_holder' and p.status = 'active')) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_months is not null and (p_months < 1 or p_months > 60) then return null; end if;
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
revoke all on function public.recommended_bid_in(uuid, int) from public, anon, authenticated;

create or replace function public.recommended_bid(p_lot_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select public.recommended_bid_in(p_lot_id, null) $$;
revoke all on function public.recommended_bid(uuid) from public, anon;
grant execute on function public.recommended_bid(uuid) to authenticated;

create or replace function public.recommended_bid_periods(p_lot_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('auto', public.recommended_bid_in(p_lot_id, null),
    'periods', jsonb_build_object('1', public.recommended_bid_in(p_lot_id, 1), '2', public.recommended_bid_in(p_lot_id, 2), '3', public.recommended_bid_in(p_lot_id, 3), '4', public.recommended_bid_in(p_lot_id, 4)))
$$;
revoke all on function public.recommended_bid_periods(uuid) from public, anon;
grant execute on function public.recommended_bid_periods(uuid) to authenticated;
