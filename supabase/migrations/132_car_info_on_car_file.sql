-- 132: all the car information is typed once, on the car file (Car progress, Car section).
-- The invoice only shows it. New on the car file: model code, fuel, colour code, seats (engine size and first registration month already exist).
-- Run after 131. Safe to run twice.

alter table public.car_files add column if not exists model_code text;
alter table public.car_files add column if not exists fuel text;
alter table public.car_files add column if not exists color_code text;
alter table public.car_files add column if not exists seats integer check (seats is null or seats >= 0);

-- cars that came from a bid keep what the auction sheet already said
update public.car_files c set
  model_code = coalesce(c.model_code, nullif(btrim(l.model_code), '')),
  fuel = coalesce(c.fuel, nullif(btrim(l.fuel), '')),
  seats = coalesce(c.seats, l.seats),
  engine_cc = coalesce(c.engine_cc, l.engine_cc),
  first_reg_month = coalesce(c.first_reg_month, nullif(l.first_reg_month, 0))
from public.lots l where l.id = c.lot_id;

-- the invoice car details: every one comes from the car file when there is one (a hand-typed order with no car file keeps its own)
create or replace function public.money_inv_car(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; l public.lots; cf public.car_files; d jsonb; s jsonb; fam text; trim_ text;
begin
  select * into o from public.money_orders where id = p_order;
  select * into l from public.lots where id = o.lot_id;
  select * into cf from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1;
  select data into s from public.invoice_setup where id;
  fam := coalesce(nullif(btrim(l.model_family), ''), split_part(coalesce(l.model, ''), ' ', 1));
  trim_ := case when upper(coalesce(l.model, '')) like upper(fam) || '%' then btrim(substr(l.model, length(fam) + 1)) else coalesce(l.model, '') end;
  d := jsonb_build_object(
    'make', upper(coalesce(l.brand, '')), 'model', upper(coalesce(fam, '')),
    'grade', upper(concat_ws(' ', nullif(trim_, ''), case when l.drive = '4WD' then '4WD' end)),
    'first_reg', upper(concat_ws(' ', to_char(make_date(2000, nullif(l.first_reg_month, 0), 1), 'Mon'), l.mfg_year::text)),
    'chassis', upper(coalesce(l.chassis_no, '')), 'engine_no', upper(btrim(coalesce(cf.engine_no, ''))), 'model_code', upper(coalesce(l.model_code, '')),
    'engine_cc', coalesce(l.engine_cc::text, ''), 'fuel', upper(coalesce(l.fuel, '')),
    'color', upper(coalesce(l.color, '')), 'color_code', '',
    'mileage_km', coalesce(l.mileage_km::text, ''), 'seats', coalesce(l.seats::text, ''),
    'loading_port', coalesce(s -> 'loading_ports' ->> 0, ''), 'discharge_port', coalesce(s -> 'discharge_ports' ->> 0, ''),
    'ship_term', coalesce(s ->> 'ship_term', 'CIF'));
  if cf.id is not null then
    d := d || jsonb_strip_nulls(jsonb_build_object('make', nullif(upper(btrim(coalesce(cf.brand, ''))), ''), 'model', nullif(upper(btrim(coalesce(cf.model, ''))), ''),
      'grade', nullif(upper(btrim(coalesce(cf.grade, ''))), ''), 'chassis', nullif(upper(btrim(coalesce(cf.chassis_no, ''))), ''),
      'engine_no', nullif(upper(btrim(coalesce(cf.engine_no, ''))), ''),
      'color', nullif(upper(btrim(coalesce(cf.color, ''))), ''), 'mileage_km', cf.mileage_km::text,
      'first_reg', case when cf.mfg_year is not null then upper(concat_ws(' ', to_char(make_date(2000, nullif(cf.first_reg_month, 0), 1), 'Mon'), cf.mfg_year::text)) end,
      'model_code', nullif(upper(btrim(coalesce(cf.model_code, ''))), ''), 'engine_cc', cf.engine_cc::text,
      'fuel', nullif(upper(btrim(coalesce(cf.fuel, ''))), ''), 'color_code', nullif(upper(btrim(coalesce(cf.color_code, ''))), ''), 'seats', cf.seats::text));
    return d || (o.inv - array['make', 'model', 'grade', 'chassis', 'engine_no', 'color', 'mileage_km', 'first_reg', 'model_code', 'engine_cc', 'fuel', 'color_code', 'seats']);
  end if;
  return d || o.inv;
end $$;

select (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'car_files' and column_name in ('model_code', 'fuel', 'color_code', 'seats')) as new_columns_should_be_4;
