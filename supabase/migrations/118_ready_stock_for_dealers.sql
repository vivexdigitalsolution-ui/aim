-- 118: Ready stock shown to dealers (AIM and Lite), photos and auction sheet, buy requests
-- Run after 117. Safe to run twice. Dealers never get the cost: they only read through ready_stock_list / ready_stock_get.

-- ── 1. what a stock car carries for the dealer's page and the import price ──
alter table public.car_files add column if not exists stock_photos text[] not null default '{}';
alter table public.car_files add column if not exists stock_sheet_url text;
alter table public.car_files add column if not exists stock_note text;
alter table public.car_files add column if not exists engine_cc integer;
alter table public.car_files add column if not exists transmission text;
alter table public.car_files add column if not exists first_reg_month integer;
alter table public.car_files add column if not exists vehicle_type text;
alter table public.car_files add column if not exists stock_public boolean not null default false;      -- shown to dealers
alter table public.car_files drop constraint if exists car_files_vehicle_type_check;
alter table public.car_files add constraint car_files_vehicle_type_check check (vehicle_type is null or vehicle_type in ('car', 'non_car'));
alter table public.car_files drop constraint if exists car_files_first_reg_month_check;
alter table public.car_files add constraint car_files_first_reg_month_check check (first_reg_month is null or first_reg_month between 1 and 12);

-- ── 2. photos and sheets: a public store (the same kind of pictures One price cars have), only admin and manager add or remove ──
do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('stock-cars', 'stock-cars', true, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
  on conflict (id) do update set public = true, file_size_limit = 10485760, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];
  drop policy if exists stock_cars_add on storage.objects;
  create policy stock_cars_add on storage.objects for insert to authenticated with check (bucket_id = 'stock-cars' and (select public.stock_boss()));
  drop policy if exists stock_cars_change on storage.objects;
  create policy stock_cars_change on storage.objects for update to authenticated using (bucket_id = 'stock-cars' and (select public.stock_boss()));
  drop policy if exists stock_cars_remove on storage.objects;
  create policy stock_cars_remove on storage.objects for delete to authenticated using (bucket_id = 'stock-cars' and (select public.stock_boss()));
end $$;

-- ── 3. admin and manager: the details, and the switch that shows the car to dealers ──
create or replace function public.stock_set_details(p_file uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare ph text[];
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  if p ? 'photos' then select coalesce(array_agg(x), '{}') into ph from jsonb_array_elements_text(p -> 'photos') x; end if;
  update public.car_files set
    stock_photos = case when p ? 'photos' then ph else stock_photos end,
    stock_sheet_url = case when p ? 'sheet' then nullif(btrim(p ->> 'sheet'), '') else stock_sheet_url end,
    stock_note = case when p ? 'note' then nullif(btrim(p ->> 'note'), '') else stock_note end,
    engine_cc = case when p ? 'engine_cc' then nullif(p ->> 'engine_cc', '')::integer else engine_cc end,
    transmission = case when p ? 'transmission' then nullif(btrim(p ->> 'transmission'), '') else transmission end,
    first_reg_month = case when p ? 'first_reg_month' then nullif(p ->> 'first_reg_month', '')::integer else first_reg_month end,
    vehicle_type = case when p ? 'vehicle_type' then nullif(p ->> 'vehicle_type', '') else vehicle_type end,
    color = case when p ? 'color' then nullif(btrim(p ->> 'color'), '') else color end,
    grade = case when p ? 'grade' then nullif(btrim(p ->> 'grade'), '') else grade end,
    mileage_km = case when p ? 'mileage_km' then nullif(p ->> 'mileage_km', '')::integer else mileage_km end
  where id = p_file and (source = 'stock' or was_stock);
  if not found then raise exception 'This is not a stock car'; end if;
end $$;

create or replace function public.stock_set_public(p_file uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare f public.car_files;
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file and source = 'stock';
  if f.id is null then raise exception 'This car is not in stock'; end if;
  if p_on then
    if coalesce(f.sell_price_jpy, 0) <= 0 then raise exception 'Set the selling price first'; end if;
    if f.sell_basis <> 'cif' then raise exception 'Only CIF cars can be shown for now (FOB comes later)'; end if;
    if coalesce(array_length(f.stock_photos, 1), 0) = 0 then raise exception 'Add at least one photo first'; end if;
  end if;
  update public.car_files set stock_public = p_on where id = p_file;
end $$;

-- the staff list gets the new fields
create or replace function public.stock_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', f.id, 'no', f.no, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'grade', f.grade, 'chassis_no', f.chassis_no, 'mileage_km', f.mileage_km,
      'auction_house', f.auction_house, 'lot_no', f.lot_no, 'won_at', f.won_at, 'cost_jpy', f.won_price_jpy, 'sell_price_jpy', f.sell_price_jpy, 'sell_basis', f.sell_basis,
      'in_stock', f.source = 'stock', 'reserved_dealer_id', f.reserved_dealer_id, 'reserved_name', (select d.name from public.dealers d where d.id = f.reserved_dealer_id), 'reserved_at', f.reserved_at,
      'sold_to', case when f.source <> 'stock' then f.party_name end, 'closed_at', f.closed_at, 'updated_at', f.updated_at,
      'photos', f.stock_photos, 'sheet', f.stock_sheet_url, 'note', f.stock_note, 'engine_cc', f.engine_cc, 'transmission', f.transmission, 'color', f.color,
      'first_reg_month', f.first_reg_month, 'vehicle_type', f.vehicle_type, 'public', f.stock_public,
      'requests', (select count(*) from public.stock_requests r where r.file_id = f.id and r.status = 'open')
    ) order by f.created_at desc) from public.car_files f where f.source = 'stock' or f.was_stock), '[]'::jsonb);
end $$;

-- ── 4. what the dealer may read: no cost, no margin, no dealer names ──
create or replace function public.stock_viewer() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and status = 'active' and role in ('ap_holder', 'admin', 'manager', 'staff'))
$$;

create or replace function public.ready_stock_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.stock_viewer() then raise exception 'not allowed' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', f.id, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'first_reg_month', f.first_reg_month, 'grade', f.grade, 'mileage_km', f.mileage_km,
      'color', f.color, 'engine_cc', f.engine_cc, 'transmission', f.transmission, 'vehicle_type', f.vehicle_type, 'photos', f.stock_photos,
      'price_jpy', f.sell_price_jpy, 'basis', f.sell_basis, 'listed_at', f.updated_at
    ) order by f.updated_at desc) from public.car_files f
    where f.source = 'stock' and f.stock_public and f.reserved_dealer_id is null and coalesce(f.sell_price_jpy, 0) > 0), '[]'::jsonb);
end $$;

create or replace function public.ready_stock_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not public.stock_viewer() then raise exception 'not allowed' using errcode = '42501'; end if;
  select jsonb_build_object(
      'id', f.id, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'first_reg_month', f.first_reg_month, 'grade', f.grade, 'mileage_km', f.mileage_km,
      'color', f.color, 'engine_cc', f.engine_cc, 'transmission', f.transmission, 'vehicle_type', f.vehicle_type, 'chassis_no', f.chassis_no, 'photos', f.stock_photos,
      'sheet', f.stock_sheet_url, 'note', f.stock_note, 'price_jpy', f.sell_price_jpy, 'basis', f.sell_basis,
      'reserved', f.reserved_dealer_id is not null)
    into r from public.car_files f
   where f.id = p_id and f.source = 'stock' and f.stock_public and coalesce(f.sell_price_jpy, 0) > 0;
  return r;
end $$;

-- ── 5. a dealer asks to buy a stock car ──
create table if not exists public.stock_requests (
  id         uuid primary key default gen_random_uuid(),
  file_id    uuid not null references public.car_files(id) on delete cascade,
  dealer_id  uuid references public.dealers(id) on delete set null,
  status     text not null default 'open' check (status in ('open', 'reserved', 'closed')),
  ap_note    text, team_note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists stock_requests_status_idx on public.stock_requests (status, created_at desc);
alter table public.stock_requests enable row level security;
drop policy if exists stock_req_staff_read on public.stock_requests;
create policy stock_req_staff_read on public.stock_requests for select using (public.staff_in(array['bids']));
drop policy if exists stock_req_dealer_read on public.stock_requests;
create policy stock_req_dealer_read on public.stock_requests for select using (exists (select 1 from public.dealers d where d.id = dealer_id and d.profile_id = auth.uid()));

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
  select p.id, 'new_stock_request', 'Stock request: ' || concat_ws(' ', f.brand, f.model, f.mfg_year::text), d.name || ' asked to buy this stock car', '/bids?view=stock', 'stock-req-' || v
    from public.profiles p where p.status = 'active' and p.role in ('admin', 'staff', 'manager')
  on conflict do nothing;
  return v;
end $$;

-- staff close a request; admin and manager can reserve the car for the dealer (selling is on the Stock page)
create or replace function public.stock_request_set(p_id uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.stock_requests;
begin
  if not public.staff_in(array['bids']) then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into r from public.stock_requests where id = p_id for update;
  if r.id is null then raise exception 'Request not found'; end if;
  if p_action = 'reserve' then
    if not public.stock_boss() then raise exception 'Admin and manager reserve the car' using errcode = '42501'; end if;
    perform public.stock_reserve(r.file_id, r.dealer_id);
    update public.stock_requests set status = 'reserved', team_note = coalesce(nullif(btrim(p_note), ''), team_note), updated_at = now() where id = p_id;
    update public.stock_requests set status = 'closed', updated_at = now() where file_id = r.file_id and id <> p_id and status = 'open';
  elsif p_action = 'close' then
    update public.stock_requests set status = 'closed', team_note = coalesce(nullif(btrim(p_note), ''), team_note), updated_at = now() where id = p_id;
  elsif p_action = 'open' then
    update public.stock_requests set status = 'open', updated_at = now() where id = p_id;
  else raise exception 'Unknown action'; end if;
end $$;

revoke all on function public.stock_set_details(uuid, jsonb), public.stock_set_public(uuid, boolean), public.stock_list(), public.stock_viewer(), public.ready_stock_list(), public.ready_stock_get(uuid),
  public.stock_buy_request(uuid, text), public.stock_request_set(uuid, text, text) from public, anon;
grant execute on function public.stock_set_details(uuid, jsonb), public.stock_set_public(uuid, boolean), public.stock_list(), public.stock_viewer(), public.ready_stock_list(), public.ready_stock_get(uuid),
  public.stock_buy_request(uuid, text), public.stock_request_set(uuid, text, text) to authenticated;
