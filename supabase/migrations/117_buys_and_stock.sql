-- 117: Bid & Buy (One price buys) and the Stock page
-- Run after 116. Safe to run twice.

-- ── 0. who may open the new screens (Daily list had no rows: staff and managers could not open it) ──
insert into public.role_access_default (role, screen, allowed) values
  ('manager','stock',true), ('staff','stock',false), ('accounts','stock',false), ('japan','stock',false),
  ('manager','autolist',true), ('staff','autolist',true), ('accounts','autolist',false), ('japan','autolist',false)
on conflict (role, screen) do nothing;
insert into public.role_access (role, screen, allowed) values
  ('manager','stock',true), ('staff','stock',false), ('accounts','stock',false), ('japan','stock',false),
  ('manager','autolist',true), ('staff','autolist',true), ('accounts','autolist',false), ('japan','autolist',false)
on conflict (role, screen) do nothing;

-- the purchase type stays "stock" after the car is sold (it was bought as stock)
create or replace function public.car_files_purchase_type() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.source = 'stock' then new.purchase_type := 'stock'; end if;
  return new;
end $$;

create or replace function public.stock_boss() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'manager') and status = 'active')
$$;

-- ── 1. One price buys ──
create table if not exists public.one_price_buys (
  id            uuid primary key default gen_random_uuid(),
  one_price_id  uuid references public.one_price_lots(id) on delete set null,
  dealer_id     uuid references public.dealers(id) on delete set null,
  started_by    text not null default 'staff' check (started_by in ('dealer', 'staff')),
  status        text not null default 'to_buy' check (status in ('to_buy', 'submitted', 'confirmed', 'rejected', 'cancelled')),
  brand         text, model text, mfg_year integer, grade text, chassis_no text, mileage_km integer, color text,
  venue         text, lot_ref text,
  price_jpy     numeric,
  ap_note       text, team_note text,
  submitted_at  timestamptz,               -- the purchase date: when we submitted the buy
  pay_by        date,                      -- payment deadline to ASNET
  file_id       uuid references public.car_files(id) on delete set null,
  created_by    uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists one_price_buys_status_idx on public.one_price_buys (status, created_at desc);
alter table public.one_price_buys enable row level security;
drop policy if exists buys_staff_read on public.one_price_buys;
create policy buys_staff_read on public.one_price_buys for select using (public.staff_in(array['bids']));
drop policy if exists buys_dealer_read on public.one_price_buys;
create policy buys_dealer_read on public.one_price_buys for select using (exists (select 1 from public.dealers d where d.id = dealer_id and d.profile_id = auth.uid()));

-- a dealer asks to buy a One price car
create or replace function public.buy_request(p_one_price uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.one_price_lots; d public.dealers; v uuid; me public.profiles;
begin
  if auth.uid() is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into me from public.profiles where id = auth.uid();
  if me.role <> 'ap_holder' or me.status <> 'active' then raise exception 'Only an active dealer can ask to buy' using errcode = '42501'; end if;
  select * into l from public.one_price_lots where id = p_one_price;
  if l.id is null then raise exception 'This car is no longer available'; end if;
  if coalesce(l.price_jpy, 0) <= 0 then raise exception 'The price is not open yet'; end if;
  select * into d from public.dealers where profile_id = auth.uid() limit 1;
  if d.id is null then raise exception 'Your dealer record is not ready: ask our team'; end if;
  select id into v from public.one_price_buys where one_price_id = l.id and dealer_id = d.id and status in ('to_buy', 'submitted', 'confirmed') limit 1;
  if v is not null then return v; end if;
  insert into public.one_price_buys (one_price_id, dealer_id, started_by, brand, model, mfg_year, grade, chassis_no, mileage_km, color, venue, lot_ref, price_jpy, ap_note, created_by)
  values (l.id, d.id, 'dealer', l.brand, l.model, l.mfg_year, coalesce(l.auction_grade, l.grade), l.chassis_no, l.mileage_km, l.color,
          coalesce(l.source, 'asnet'), l.ex_key, l.price_jpy, nullif(btrim(p_note), ''), auth.uid())
  returning id into v;
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
  select p.id, 'new_buy', 'Buy request: ' || concat_ws(' ', l.brand, l.model, l.mfg_year::text), d.name || ' asked to buy at ¥' || to_char(l.price_jpy, 'FM999,999,999,999'), '/bids?view=buys', 'buy-' || v
    from public.profiles p where p.status = 'active' and p.role in ('admin', 'staff', 'manager')
  on conflict do nothing;
  return v;
end $$;

-- staff start a buy for a dealer
create or replace function public.buy_start(p_one_price uuid, p_dealer uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.one_price_lots; v uuid;
begin
  if not public.staff_in(array['bids']) then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into l from public.one_price_lots where id = p_one_price;
  if l.id is null then raise exception 'This car is no longer available'; end if;
  if not exists (select 1 from public.dealers where id = p_dealer) then raise exception 'Choose the dealer'; end if;
  select id into v from public.one_price_buys where one_price_id = l.id and dealer_id = p_dealer and status in ('to_buy', 'submitted', 'confirmed') limit 1;
  if v is not null then return v; end if;
  insert into public.one_price_buys (one_price_id, dealer_id, started_by, brand, model, mfg_year, grade, chassis_no, mileage_km, color, venue, lot_ref, price_jpy, ap_note, created_by)
  values (l.id, p_dealer, 'staff', l.brand, l.model, l.mfg_year, coalesce(l.auction_grade, l.grade), l.chassis_no, l.mileage_km, l.color,
          coalesce(l.source, 'asnet'), l.ex_key, nullif(l.price_jpy, 0), nullif(btrim(p_note), ''), auth.uid())
  returning id into v;
  return v;
end $$;

-- staff move a buy along: submitted (purchase date), confirmed (makes the car file), rejected, back to waiting
create or replace function public.buy_set(p_id uuid, p_status text, p_pay_by date default null, p_submitted_at timestamptz default null, p_note text default null, p_price numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.one_price_buys; v uuid; d public.dealers;
begin
  if not public.staff_in(array['bids']) then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_status not in ('to_buy', 'submitted', 'confirmed', 'rejected', 'cancelled') then raise exception 'Unknown status'; end if;
  select * into b from public.one_price_buys where id = p_id for update;
  if b.id is null then raise exception 'Buy not found'; end if;
  if b.file_id is not null and p_status in ('to_buy', 'rejected', 'cancelled') then raise exception 'The car file is already made: change it there'; end if;
  if p_status in ('submitted', 'confirmed') then
    if coalesce(p_price, b.price_jpy, 0) <= 0 then raise exception 'Type the price'; end if;
    if coalesce(p_pay_by, b.pay_by) is null then raise exception 'Type the ASNET payment deadline'; end if;
  end if;
  update public.one_price_buys set status = p_status,
    price_jpy = coalesce(p_price, price_jpy),
    pay_by = case when p_status = 'to_buy' then null else coalesce(p_pay_by, pay_by) end,
    submitted_at = case when p_status = 'to_buy' then null when p_status in ('submitted', 'confirmed') then coalesce(p_submitted_at, submitted_at, now()) else submitted_at end,
    team_note = coalesce(nullif(btrim(p_note), ''), team_note), updated_at = now()
  where id = p_id returning * into b;
  if p_status = 'confirmed' and b.file_id is null then
    select * into d from public.dealers where id = b.dealer_id;
    insert into public.car_files (source, ap_id, dealer_id, party_name, party_phone, brand, model, mfg_year, grade, color, chassis_no, mileage_km, auction_house, lot_no,
                                  offer_jpy, deal_basis, sees_won_price, result, won_price_jpy, won_at, auction_due, purchase_type)
    values (case when b.started_by = 'dealer' then 'system' else 'whatsapp' end, d.profile_id, b.dealer_id, coalesce(d.name, 'Dealer'), d.phone,
            coalesce(nullif(btrim(b.brand), ''), 'Car'), coalesce(nullif(btrim(b.model), ''), 'One price'), case when b.mfg_year between 1950 and 2100 then b.mfg_year end,
            b.grade, b.color, b.chassis_no, case when b.mileage_km >= 0 then b.mileage_km end, upper(coalesce(b.venue, 'ASNET')), b.lot_ref,
            b.price_jpy, 'bid_plus_fixed', true, 'won', b.price_jpy, b.submitted_at, b.pay_by, 'buy')
    returning id into v;
    update public.one_price_buys set file_id = v where id = b.id;
  end if;
  return coalesce(v, b.file_id);
end $$;

-- ── 2. Stock ──
alter table public.car_files add column if not exists sell_price_jpy numeric;
alter table public.car_files add column if not exists sell_basis text not null default 'cif';
alter table public.car_files drop constraint if exists car_files_sell_basis_check;
alter table public.car_files add constraint car_files_sell_basis_check check (sell_basis in ('cif', 'fob'));      -- Malaysia: CIF. Other countries: FOB
alter table public.car_files add column if not exists reserved_dealer_id uuid references public.dealers(id) on delete set null;
alter table public.car_files add column if not exists reserved_at timestamptz;

create or replace function public.stock_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', f.id, 'no', f.no, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'grade', f.grade, 'chassis_no', f.chassis_no, 'mileage_km', f.mileage_km,
      'auction_house', f.auction_house, 'lot_no', f.lot_no, 'won_at', f.won_at, 'cost_jpy', f.won_price_jpy, 'sell_price_jpy', f.sell_price_jpy, 'sell_basis', f.sell_basis,
      'in_stock', f.source = 'stock', 'reserved_dealer_id', f.reserved_dealer_id, 'reserved_name', (select d.name from public.dealers d where d.id = f.reserved_dealer_id), 'reserved_at', f.reserved_at,
      'sold_to', case when f.source <> 'stock' then f.party_name end, 'closed_at', f.closed_at, 'updated_at', f.updated_at
    ) order by f.created_at desc) from public.car_files f where f.source = 'stock' or f.was_stock), '[]'::jsonb);
end $$;

create or replace function public.stock_set_price(p_file uuid, p_price numeric, p_basis text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  if p_basis not in ('cif', 'fob') then raise exception 'Choose CIF or FOB'; end if;
  if p_price is not null and p_price < 0 then raise exception 'The price cannot be negative'; end if;
  update public.car_files set sell_price_jpy = nullif(p_price, 0), sell_basis = p_basis where id = p_file and source = 'stock';
  if not found then raise exception 'This car is not in stock'; end if;
end $$;

create or replace function public.stock_reserve(p_file uuid, p_dealer uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  if p_dealer is not null and not exists (select 1 from public.dealers where id = p_dealer) then raise exception 'Choose the dealer'; end if;
  update public.car_files set reserved_dealer_id = p_dealer, reserved_at = case when p_dealer is null then null else now() end where id = p_file and source = 'stock';
  if not found then raise exception 'This car is not in stock'; end if;
end $$;

-- sell: the stock car becomes a normal dealer order on the same file
create or replace function public.stock_sell(p_file uuid, p_dealer uuid, p_price numeric, p_basis text, p_deposit numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not public.stock_boss() then raise exception 'Admin and manager only' using errcode = '42501'; end if;
  if p_basis not in ('cif', 'fob') then raise exception 'Choose CIF or FOB'; end if;
  if coalesce(p_price, 0) <= 0 then raise exception 'Type the selling price'; end if;
  if not exists (select 1 from public.dealers where id = p_dealer) then raise exception 'Choose the dealer'; end if;
  update public.car_files set source = 'whatsapp', dealer_id = p_dealer, offer_jpy = p_price, deal_basis = case when p_basis = 'cif' then 'cif' else 'bid_plus_fixed' end,
         sees_won_price = false, deposit_jpy = p_deposit, sell_price_jpy = p_price, sell_basis = p_basis, reserved_dealer_id = null, reserved_at = null, was_stock = true
   where id = p_file and source = 'stock';
  if not found then raise exception 'This car is not in stock'; end if;
  return p_file;
end $$;

revoke all on function public.buy_request(uuid, text), public.buy_start(uuid, uuid, text), public.buy_set(uuid, text, date, timestamptz, text, numeric),
  public.stock_list(), public.stock_set_price(uuid, numeric, text), public.stock_reserve(uuid, uuid), public.stock_sell(uuid, uuid, numeric, text, numeric), public.stock_boss() from public, anon;
grant execute on function public.buy_request(uuid, text), public.buy_start(uuid, uuid, text), public.buy_set(uuid, text, date, timestamptz, text, numeric),
  public.stock_list(), public.stock_set_price(uuid, numeric, text), public.stock_reserve(uuid, uuid), public.stock_sell(uuid, uuid, numeric, text, numeric), public.stock_boss() to authenticated;
