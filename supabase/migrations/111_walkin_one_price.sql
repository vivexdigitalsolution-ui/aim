-- 111: One price cars on the walk-in link, next to the bidding cars, in one list.
--   Needs migration 110 first. Run in the Japan Auction project > SQL Editor. Safe to run again.
--   A car on a walk-in link is now either a bidding car (walkin_cars.lot_id) or a One price car (walkin_cars.one_price_id).
--   `car_key` is whichever of the two is set: it is the id in the car page address, so the two kinds never clash.

alter table public.walkin_cars drop constraint if exists walkin_cars_pkey;
alter table public.walkin_cars alter column lot_id drop not null;
alter table public.walkin_cars add column if not exists one_price_id uuid references public.one_price_lots (id) on delete cascade;
alter table public.walkin_cars add column if not exists car_key uuid generated always as (coalesce(lot_id, one_price_id)) stored;
create unique index if not exists walkin_cars_key_idx on public.walkin_cars (link_id, car_key);
alter table public.walkin_cars drop constraint if exists walkin_cars_one_kind;
alter table public.walkin_cars add constraint walkin_cars_one_kind check (lot_id is not null or one_price_id is not null);

-- staff: make the link. Rows carry lot_id (the car's id), kind ('bid' or 'one_price'), title, year, km, grade, venue, car_myr, duty_myr, fees_myr, total_myr and margin_myr.
create or replace function public.walkin_publish(p_label text, p_phone text, p_whatsapp text, p_hours int, p_model text, p_mode text, p_value numeric, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n int := 0; r jsonb; v_id uuid; l public.walkin_links;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if length(btrim(coalesce(p_label, ''))) < 2 then raise exception 'Type the customer''s name'; end if;
  if length(regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g')) < 8 then raise exception 'Type our WhatsApp number first, so the customer can reach us'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'No car to show'; end if;
  insert into public.walkin_links (label, phone, whatsapp, model, margin_mode, margin_value, hours, expires_at)
  values (left(btrim(p_label), 120), left(regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g'), 24), left(regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), 20), left(coalesce(p_model, ''), 160),
    case when p_mode = 'amt' then 'amt' else 'pct' end, coalesce(p_value, 0), greatest(1, least(coalesce(p_hours, 48), 720)),
    now() + make_interval(hours => greatest(1, least(coalesce(p_hours, 48), 720))))
  returning * into l;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_id := (r ->> 'lot_id')::uuid;
    if coalesce(r ->> 'kind', 'bid') = 'one_price' then
      if exists (select 1 from public.one_price_lots where one_price_lots.id = v_id) then
        insert into public.walkin_cars (link_id, one_price_id, snap, margin_myr, sort)
        values (l.id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), n)
        on conflict (link_id, car_key) do nothing;
        n := n + 1;
      end if;
    elsif exists (select 1 from public.lots where lots.id = v_id) then
      insert into public.walkin_cars (link_id, lot_id, snap, margin_myr, sort)
      values (l.id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), n)
      on conflict (link_id, car_key) do nothing;
      n := n + 1;
    end if;
  end loop;
  if n = 0 then raise exception 'No car to show'; end if;
  return jsonb_build_object('id', l.id, 'token', l.token, 'cars', n, 'expires_at', l.expires_at);
end $$;

-- the customer (no login): the list, bidding and One price cars together. Counts the visit for staff.
create or replace function public.walkin_get(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare w public.walkin_links;
begin
  select * into w from public.walkin_links where token = p_token;
  if w.id is null then return null; end if;
  if w.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', w.whatsapp); end if;
  update public.walkin_links set opens = opens + 1, last_opened_at = now() where id = w.id;
  return jsonb_build_object('label', w.label, 'whatsapp', w.whatsapp, 'expires_at', w.expires_at,
    'items', coalesce((select jsonb_agg(x.j order by x.sort) from (
        select c.sort, jsonb_build_object('lot_id', c.car_key, 'kind', 'bid', 'closes_at', l.bid_deadline, 'photo', l.photos -> 0) || c.snap as j
          from public.walkin_cars c join public.lots l on l.id = c.lot_id where c.link_id = w.id and l.bid_deadline > now()
        union all
        select c.sort, jsonb_build_object('lot_id', c.car_key, 'kind', 'one_price', 'closes_at', o.deadline, 'photo', to_jsonb(o.photos) -> 0) || c.snap
          from public.walkin_cars c join public.one_price_lots o on o.id = c.one_price_id
          where c.link_id = w.id and (o.deadline > now() or (o.deadline is null and o.source = 'asnet'))
      ) x), '[]'::jsonb));
end $$;

create or replace function public.walkin_car(p_token text, p_lot uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w public.walkin_links; c public.walkin_cars; l public.lots; o public.one_price_lots;
begin
  select * into w from public.walkin_links where token = p_token;
  if w.id is null then return null; end if;
  if w.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', w.whatsapp); end if;
  select * into c from public.walkin_cars where link_id = w.id and car_key = p_lot;
  if c.car_key is null then return null; end if;
  if c.lot_id is not null then
    select * into l from public.lots where id = c.lot_id and bid_deadline > now();
    if l.id is null then return null; end if;
    return jsonb_build_object('label', w.label, 'whatsapp', w.whatsapp, 'expires_at', w.expires_at, 'lot_id', l.id, 'kind', 'bid', 'closes_at', l.bid_deadline, 'photos', l.photos,
      'brand', l.brand, 'model', l.model, 'grade', l.grade, 'interior_grade', l.interior_grade, 'year', l.mfg_year, 'km', l.mileage_km, 'cc', l.engine_cc,
      'transmission', l.transmission, 'fuel', l.fuel, 'drive', l.drive, 'color', l.color, 'equipment', l.equipment, 'venue', l.venue) || c.snap;
  end if;
  select * into o from public.one_price_lots where id = c.one_price_id and (deadline > now() or (deadline is null and source = 'asnet'));
  if o.id is null then return null; end if;
  return jsonb_build_object('label', w.label, 'whatsapp', w.whatsapp, 'expires_at', w.expires_at, 'lot_id', o.id, 'kind', 'one_price', 'closes_at', o.deadline, 'photos', to_jsonb(o.photos),
    'brand', o.brand, 'model', o.model, 'grade', o.auction_grade, 'year', o.mfg_year, 'km', o.mileage_km, 'cc', o.engine_cc,
    'transmission', o.transmission, 'fuel', o.fuel, 'drive', o.drive, 'color', o.color, 'equipment', o.equipment, 'venue', o.venue) || c.snap;
end $$;

do $$
declare f text;
begin
  execute 'revoke all on function public.walkin_publish(text,text,text,int,text,text,numeric,jsonb) from public, anon';
  execute 'grant execute on function public.walkin_publish(text,text,text,int,text,text,numeric,jsonb) to authenticated';
  foreach f in array array['walkin_get(text)', 'walkin_car(text,uuid)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

select (select count(*) from public.walkin_cars) as walkin_cars, (select count(*) from public.walkin_cars where one_price_id is not null) as one_price_cars;
