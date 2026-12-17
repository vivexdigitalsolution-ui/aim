-- TC-web cars: the model name (model_family) is set by the scraper, not looked up from the USS model list.
-- The trigger of migration 55 looked it up by maker_code + car_code. TC-web's codes are its own (not USS's), so nothing matched and
-- every TC-web bidding car got an EMPTY model_family: the cars page Model list and Model filter could not find them.
-- The function below is the live one, with one line added at the top: a TC-web car is left as the scraper wrote it. Safe to run again.
create or replace function public.set_vehicle_type_from_model() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.source = 'tcweb' then return new; end if;
  select m.vehicle_type into new.vehicle_type from public.scraper_models m where m.brand_code = new.maker_code and m.code = new.car_code;
  if tg_table_name = 'lots' then
    select m.name into new.model_family from public.scraper_models m where m.brand_code = new.maker_code and m.code = new.car_code;
  end if;
  return new;
end $$;

-- the TC-web cars saved so far: model name from the target they were read for (the same names as the USS cars use)
update public.lots l set model_family = t.model_name
from public.scrape_targets t
where l.source = 'tcweb' and t.source = 'tcweb' and t.maker_code = l.maker_code and t.car_code = l.car_code and l.model_family is distinct from t.model_name;

-- a TC-web One price car: `model` is the model itself ("NX"), the trim is in `grade` (like USS and ASNET)
update public.one_price_lots o set model = t.model_name
from public.scrape_targets t
where o.source = 'tcweb' and t.source = 'tcweb' and t.maker_code = o.maker_code and t.car_code = o.car_code and o.model is distinct from t.model_name;
