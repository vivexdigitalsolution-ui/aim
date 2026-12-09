-- 109: One price cars on the AP-holder promo list (the share link), next to the bidding cars, in one list.
--   Needs migration 107 first. Run in the Japan Auction project > SQL Editor. Safe to run again.
--   A published car is now either a bidding car (promo_cars.lot_id) or a One price car (promo_cars.one_price_id).
--   `car_key` is whichever of the two is set: it is the id used in the car page address, so the two kinds never clash.

alter table public.promo_cars drop constraint if exists promo_cars_pkey;
alter table public.promo_cars alter column lot_id drop not null;
alter table public.promo_cars add column if not exists one_price_id uuid references public.one_price_lots (id) on delete cascade;
alter table public.promo_cars add column if not exists car_key uuid generated always as (coalesce(lot_id, one_price_id)) stored;
create unique index if not exists promo_cars_key_idx on public.promo_cars (car_key);
alter table public.promo_cars drop constraint if exists promo_cars_one_kind;
alter table public.promo_cars add constraint promo_cars_one_kind check (lot_id is not null or one_price_id is not null);

alter table public.promo_leads add column if not exists one_price_id uuid references public.one_price_lots (id) on delete set null;

-- staff: publish the Offer report (rows carry `lot_id` = the car's id and `kind` = 'bid' or 'one_price')
create or replace function public.promo_publish(p_rows jsonb, p_intro text, p_whatsapp text) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; r jsonb; v_id uuid;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'Nothing to publish'; end if;
  if length(regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g')) < 8 then raise exception 'Type our WhatsApp number first, so customers can reach us'; end if;
  delete from public.promo_cars where true;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_id := (r ->> 'lot_id')::uuid;
    if coalesce(r ->> 'kind', 'bid') = 'one_price' then
      if exists (select 1 from public.one_price_lots where one_price_lots.id = v_id) then
        insert into public.promo_cars (one_price_id, snap, sort) values (v_id, r - 'lot_id', n)
        on conflict (car_key) do update set snap = excluded.snap, sort = excluded.sort;
        n := n + 1;
      end if;
    elsif exists (select 1 from public.lots where lots.id = v_id) then
      insert into public.promo_cars (lot_id, snap, sort) values (v_id, r - 'lot_id', n)
      on conflict (car_key) do update set snap = excluded.snap, sort = excluded.sort;
      n := n + 1;
    end if;
  end loop;
  update public.promo_settings set intro = coalesce(left(p_intro, 600), ''), whatsapp = coalesce(left(regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), 20), ''), published_at = now(), updated_at = now() where id;
  return n;
end $$;

-- the link, for staff: how many cars are still open
create or replace function public.promo_link_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.promo_settings;
  return jsonb_build_object('token', s.token, 'intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at,
    'cars', (select count(*) from public.promo_cars c
      left join public.lots l on l.id = c.lot_id
      left join public.one_price_lots o on o.id = c.one_price_id
      where l.bid_deadline > now() or o.deadline > now() or (o.id is not null and o.deadline is null and o.source = 'asnet')));
end $$;

-- the visitor (no login): the list, with bidding and One price cars together
create or replace function public.promo_get(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then return null; end if;
  return jsonb_build_object('intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at,
    'items', coalesce((select jsonb_agg(x.j order by x.sort) from (
        select c.sort, jsonb_build_object('lot_id', c.car_key, 'kind', 'bid', 'closes_at', l.bid_deadline, 'photo', l.photos -> 0) || c.snap as j
          from public.promo_cars c join public.lots l on l.id = c.lot_id where l.bid_deadline > now()
        union all
        select c.sort, jsonb_build_object('lot_id', c.car_key, 'kind', 'one_price', 'closes_at', o.deadline, 'photo', to_jsonb(o.photos) -> 0) || c.snap
          from public.promo_cars c join public.one_price_lots o on o.id = c.one_price_id
          where o.deadline > now() or (o.deadline is null and o.source = 'asnet')
      ) x), '[]'::jsonb));
end $$;

create or replace function public.promo_car(p_token text, p_lot uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings; c public.promo_cars; l public.lots; o public.one_price_lots;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then return null; end if;
  select * into c from public.promo_cars where car_key = p_lot;
  if c.car_key is null then return null; end if;
  if c.lot_id is not null then
    select * into l from public.lots where id = c.lot_id and bid_deadline > now();
    if l.id is null then return null; end if;
    return jsonb_build_object('whatsapp', s.whatsapp, 'published_at', s.published_at, 'lot_id', l.id, 'kind', 'bid', 'closes_at', l.bid_deadline, 'photos', l.photos,
      'brand', l.brand, 'model', l.model, 'grade', l.grade, 'interior_grade', l.interior_grade, 'year', l.mfg_year, 'km', l.mileage_km, 'cc', l.engine_cc,
      'transmission', l.transmission, 'fuel', l.fuel, 'drive', l.drive, 'color', l.color, 'equipment', l.equipment, 'venue', l.venue) || c.snap;
  end if;
  select * into o from public.one_price_lots where id = c.one_price_id and (deadline > now() or (deadline is null and source = 'asnet'));
  if o.id is null then return null; end if;
  return jsonb_build_object('whatsapp', s.whatsapp, 'published_at', s.published_at, 'lot_id', o.id, 'kind', 'one_price', 'closes_at', o.deadline, 'photos', to_jsonb(o.photos),
    'brand', o.brand, 'model', o.model, 'grade', o.auction_grade, 'year', o.mfg_year, 'km', o.mileage_km, 'cc', o.engine_cc,
    'transmission', o.transmission, 'fuel', o.fuel, 'drive', o.drive, 'color', o.color, 'equipment', o.equipment, 'venue', o.venue) || c.snap;
end $$;

create or replace function public.promo_lead_submit(p_token text, p_lot uuid, p_kind text, p_name text, p_company text, p_phone text, p_email text, p_message text, p_ref text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare s public.promo_settings; c public.promo_cars; l public.lots; o public.one_price_lots; ph text; ttl text; code text; info jsonb;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then raise exception 'This link is not valid any more'; end if;
  if p_kind not in ('ask', 'bid', 'buy') then raise exception 'Choose what you need'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Please write your name'; end if;
  ph := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  if length(ph) < 7 then raise exception 'Please write a phone or WhatsApp number we can reach you on'; end if;
  if (select count(*) from public.promo_leads where phone = ph and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from public.promo_leads where created_at > now() - interval '1 hour') >= 300 then
    raise exception 'We already have your message. We will contact you soon.';
  end if;
  select * into c from public.promo_cars where car_key = p_lot;
  ttl := coalesce(c.snap ->> 'title', '');
  if c.one_price_id is not null and p_kind = 'bid' then raise exception 'A One price car is bought at its price, not bid on'; end if;
  if c.lot_id is not null then
    select * into l from public.lots where id = c.lot_id;
    if l.id is not null then
      info := jsonb_build_object('sale', 'bid', 'ref', upper(left(replace(l.id::text, '-', ''), 8)), 'lot_no', l.lot_no, 'venue', l.venue, 'auction_date', l.auction_date, 'closes_at', l.bid_deadline,
        'year', l.mfg_year, 'km', l.mileage_km, 'grade', l.grade, 'color', l.color, 'model_code', l.model_code, 'import_myr', c.snap -> 'import_myr', 'published_at', s.published_at);
    end if;
  elsif c.one_price_id is not null then
    select * into o from public.one_price_lots where id = c.one_price_id;
    if o.id is not null then
      info := jsonb_build_object('sale', 'one_price', 'ref', upper(left(replace(o.id::text, '-', ''), 8)), 'venue', o.venue, 'closes_at', o.deadline,
        'year', o.mfg_year, 'km', o.mileage_km, 'grade', o.auction_grade, 'color', o.color, 'model_code', o.model_code, 'import_myr', c.snap -> 'import_myr', 'published_at', s.published_at);
    end if;
  end if;
  select i.code into code from public.introducers i where i.code = upper(btrim(coalesce(p_ref, ''))) and i.status = 'approved';
  insert into public.promo_leads (lot_id, one_price_id, car_title, kind, name, company, phone, email, message, ref_code, car_info)
  values (c.lot_id, c.one_price_id, ttl, p_kind, left(btrim(p_name), 120), left(btrim(coalesce(p_company, '')), 160), left(ph, 24),
    left(btrim(coalesce(p_email, '')), 160), left(btrim(coalesce(p_message, '')), 1000), code, info);
end $$;

do $$
declare f text;
begin
  foreach f in array array['promo_publish(jsonb,text,text)', 'promo_link_get()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['promo_get(text)', 'promo_car(text,uuid)', 'promo_lead_submit(text,uuid,text,text,text,text,text,text,text)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

select (select count(*) from public.promo_cars) as published_cars, (select count(*) from public.promo_cars where one_price_id is not null) as one_price_cars;
