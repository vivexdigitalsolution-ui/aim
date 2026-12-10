-- 120: the make and model lists of the cars page, answered by the database.
-- Before: the page read the make (or model) of EVERY open car, 1,000 rows at a time (10,000+ rows), only to take away the repeats.
-- Now: the database sends back just the different values (a few dozen makes), so the page opens fast.
-- It runs as the signed-in person (security invoker), so each person sees only the cars they may see, exactly as before.

create or replace function public.car_filter_options(p_kind text, p_field text, p_brand text default null)
returns setof text
language sql
stable
security invoker
set search_path = public
as $$
  select v from (
    select distinct trim(case when p_field = 'brand' then l.brand else l.model_family end) as v
    from public.lots l
    where coalesce(p_kind, 'bidding') <> 'one_price'
      and l.bid_deadline > now() and l.my_eligible
      and (p_brand is null or l.brand = p_brand)
    union
    select distinct trim(case when p_field = 'brand' then o.brand else o.model end) as v
    from public.one_price_lots o
    where p_kind = 'one_price'
      and (o.deadline > now() or (o.source = 'asnet' and o.deadline is null))
      and (p_brand is null or o.brand = p_brand)
  ) x
  where v is not null and v <> ''
  order by v;
$$;

grant execute on function public.car_filter_options(text, text, text) to authenticated;
