-- 119: the Reserve page and the staff view of Ready stock
-- Run after 118. Safe to run twice.

-- who may open the new hub screens (admin always can)
insert into public.role_access_default (role, screen, allowed) values
  ('manager','reserve',true), ('staff','reserve',true), ('accounts','reserve',false), ('japan','reserve',false),
  ('manager','ready_stock',true), ('staff','ready_stock',true), ('accounts','ready_stock',false), ('japan','ready_stock',false)
on conflict (role, screen) do nothing;
insert into public.role_access (role, screen, allowed) values
  ('manager','reserve',true), ('staff','reserve',true), ('accounts','reserve',false), ('japan','reserve',false),
  ('manager','ready_stock',true), ('staff','ready_stock',true), ('accounts','ready_stock',false), ('japan','ready_stock',false)
on conflict (role, screen) do nothing;

-- the list: a dealer sees the cars shown to dealers that are not reserved. Staff see every priced stock car, with flags. Never the cost.
create or replace function public.ready_stock_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare staff boolean;
begin
  if not public.stock_viewer() then raise exception 'not allowed' using errcode = '42501'; end if;
  staff := exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'manager', 'staff'));
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', f.id, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'first_reg_month', f.first_reg_month, 'grade', f.grade, 'mileage_km', f.mileage_km,
      'color', f.color, 'engine_cc', f.engine_cc, 'transmission', f.transmission, 'vehicle_type', f.vehicle_type, 'photos', f.stock_photos,
      'price_jpy', f.sell_price_jpy, 'basis', f.sell_basis, 'listed_at', f.updated_at,
      'public', f.stock_public, 'reserved', f.reserved_dealer_id is not null
    ) order by f.updated_at desc) from public.car_files f
    where f.source = 'stock' and coalesce(f.sell_price_jpy, 0) > 0
      and (staff or (f.stock_public and f.reserved_dealer_id is null))), '[]'::jsonb);
end $$;

create or replace function public.ready_stock_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; staff boolean;
begin
  if not public.stock_viewer() then raise exception 'not allowed' using errcode = '42501'; end if;
  staff := exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'manager', 'staff'));
  select jsonb_build_object(
      'id', f.id, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'first_reg_month', f.first_reg_month, 'grade', f.grade, 'mileage_km', f.mileage_km,
      'color', f.color, 'engine_cc', f.engine_cc, 'transmission', f.transmission, 'vehicle_type', f.vehicle_type, 'chassis_no', f.chassis_no, 'photos', f.stock_photos,
      'sheet', f.stock_sheet_url, 'note', f.stock_note, 'price_jpy', f.sell_price_jpy, 'basis', f.sell_basis,
      'reserved', f.reserved_dealer_id is not null, 'public', f.stock_public)
    into r from public.car_files f
   where f.id = p_id and f.source = 'stock' and coalesce(f.sell_price_jpy, 0) > 0 and (staff or f.stock_public);
  return r;
end $$;

-- the alert to staff now opens the Reserve page
create or replace function public.stock_buy_request(p_file uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.car_files; d public.dealers; v uuid; me public.profiles;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or me.role <> 'ap_holder' or me.status <> 'active' then raise exception 'Only an active dealer can ask to buy' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file and source = 'stock' and stock_public and coalesce(sell_price_jpy, 0) > 0;
  if f.id is null then raise exception 'This car is no longer available'; end if;
  if f.reserved_dealer_id is not null then raise exception 'This car is reserved for another dealer'; end if;
  select * into d from public.dealers where profile_id = auth.uid() limit 1;
  if d.id is null then raise exception 'Your dealer record is not ready: ask our team'; end if;
  select id into v from public.stock_requests where file_id = f.id and dealer_id = d.id and status in ('open', 'reserved') limit 1;
  if v is not null then return v; end if;
  insert into public.stock_requests (file_id, dealer_id, ap_note) values (f.id, d.id, nullif(btrim(p_note), '')) returning id into v;
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
  select p.id, 'new_stock_request', 'Stock request: ' || concat_ws(' ', f.brand, f.model, f.mfg_year::text), d.name || ' asked to buy this stock car', '/reserve', 'stock-req-' || v
    from public.profiles p where p.status = 'active' and p.role in ('admin', 'staff', 'manager')
  on conflict do nothing;
  return v;
end $$;

revoke all on function public.ready_stock_list(), public.ready_stock_get(uuid), public.stock_buy_request(uuid, text) from public, anon;
grant execute on function public.ready_stock_list(), public.ready_stock_get(uuid), public.stock_buy_request(uuid, text) to authenticated;
