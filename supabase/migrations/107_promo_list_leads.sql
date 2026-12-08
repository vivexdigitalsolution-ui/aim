-- 107: the promo list for AP holders who have no login yet.
--   Staff pick cars with "Recommend", press Publish on the Offer report, and send ONE link. The person who opens the link sees the cars
--   (photos, specs, import price) without signing in, and each car has "Ask a question" / "I want to bid" / "I want to buy".
--   That sends a lead to staff, who follow up, invite them to register, and agree the terms before any bid or purchase.
--   Run in the Japan Auction project > SQL Editor. Safe to run again.
--   Nothing private goes out: no auction sheet, no chassis number, no source site, no history sales. Only what staff published.

-- 1 the link and the intro text (one row)
create table if not exists public.promo_settings (
  id boolean primary key default true check (id),
  token text not null default md5(gen_random_uuid()::text) || md5(gen_random_uuid()::text),
  intro text not null default '',
  whatsapp text not null default '',
  published_at timestamptz,
  updated_at timestamptz not null default now()
);
insert into public.promo_settings (id) values (true) on conflict do nothing;

-- 2 the published cars: what staff saw on the Offer report at the moment they pressed Publish
create table if not exists public.promo_cars (
  lot_id uuid primary key references public.lots (id) on delete cascade,
  snap jsonb not null,
  sort int not null default 0
);

-- 3 the enquiries
create table if not exists public.promo_leads (
  id uuid primary key default gen_random_uuid(),
  lot_id uuid references public.lots (id) on delete set null,
  car_title text not null default '',
  kind text not null check (kind in ('ask', 'bid', 'buy')),
  name text not null,
  company text not null default '',
  phone text not null,
  email text not null default '',
  message text not null default '',
  ref_code text,
  car_info jsonb,          -- the car at the moment of the enquiry: lot no, venue, auction date, price shown ... (staff only)
  status text not null default 'new' check (status in ('new', 'contacted', 'invited', 'closed')),
  staff_note text not null default '',
  handled_by uuid,
  created_at timestamptz not null default now()
);
alter table public.promo_leads add column if not exists car_info jsonb;
create index if not exists promo_leads_status_idx on public.promo_leads (status, created_at desc);

alter table public.promo_settings enable row level security;
alter table public.promo_cars enable row level security;
alter table public.promo_leads enable row level security;
drop policy if exists promo_settings_staff on public.promo_settings;
create policy promo_settings_staff on public.promo_settings for select using (public.is_staff());
drop policy if exists promo_cars_staff on public.promo_cars;
create policy promo_cars_staff on public.promo_cars for select using (public.is_staff());
drop policy if exists promo_leads_staff on public.promo_leads;
create policy promo_leads_staff on public.promo_leads for select using (public.is_staff());
revoke all on public.promo_settings, public.promo_cars, public.promo_leads from anon;
revoke insert, update, delete on public.promo_settings, public.promo_cars, public.promo_leads from authenticated;

-- 4 staff: publish what is on the Offer report now (replaces the previous list)
create or replace function public.promo_publish(p_rows jsonb, p_intro text, p_whatsapp text) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; r jsonb;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'Nothing to publish'; end if;
  if length(regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g')) < 8 then raise exception 'Type our WhatsApp number first, so customers can reach us'; end if;
  delete from public.promo_cars where true;
  for r in select * from jsonb_array_elements(p_rows) loop
    if exists (select 1 from public.lots where id = (r ->> 'lot_id')::uuid) then
      insert into public.promo_cars (lot_id, snap, sort) values ((r ->> 'lot_id')::uuid, r - 'lot_id', n)
      on conflict (lot_id) do update set snap = excluded.snap, sort = excluded.sort;
      n := n + 1;
    end if;
  end loop;
  update public.promo_settings set intro = coalesce(left(p_intro, 600), ''), whatsapp = coalesce(left(regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), 20), ''), published_at = now(), updated_at = now() where id;
  return n;
end $$;

-- the link, for staff (never shown to anyone else)
create or replace function public.promo_link_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.promo_settings;
  return jsonb_build_object('token', s.token, 'intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at,
    'cars', (select count(*) from public.promo_cars c join public.lots l on l.id = c.lot_id where l.bid_deadline > now()));
end $$;

-- a new link: the old one stops working at once
create or replace function public.promo_link_new() returns text
language plpgsql security definer set search_path = public as $$
declare t text := md5(gen_random_uuid()::text) || md5(gen_random_uuid()::text);
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  update public.promo_settings set token = t, updated_at = now() where id;
  return t;
end $$;

-- 5 the visitor (no login): the list, one car, and the enquiry
create or replace function public.promo_get(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then return null; end if;
  return jsonb_build_object('intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('lot_id', c.lot_id, 'closes_at', l.bid_deadline, 'photo', l.photos -> 0) || c.snap order by c.sort)
      from public.promo_cars c join public.lots l on l.id = c.lot_id where l.bid_deadline > now()), '[]'::jsonb));
end $$;

create or replace function public.promo_car(p_token text, p_lot uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings; c public.promo_cars; l public.lots;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then return null; end if;
  select * into c from public.promo_cars where lot_id = p_lot;
  select * into l from public.lots where id = p_lot and bid_deadline > now();
  if c.lot_id is null or l.id is null then return null; end if;
  return jsonb_build_object('whatsapp', s.whatsapp, 'published_at', s.published_at, 'lot_id', l.id, 'closes_at', l.bid_deadline, 'photos', l.photos,
    'brand', l.brand, 'model', l.model, 'grade', l.grade, 'interior_grade', l.interior_grade, 'year', l.mfg_year, 'km', l.mileage_km, 'cc', l.engine_cc,
    'transmission', l.transmission, 'fuel', l.fuel, 'drive', l.drive, 'color', l.color, 'equipment', l.equipment, 'venue', l.venue) || c.snap;
end $$;

create or replace function public.promo_lead_submit(p_token text, p_lot uuid, p_kind text, p_name text, p_company text, p_phone text, p_email text, p_message text, p_ref text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare s public.promo_settings; c public.promo_cars; l public.lots; ph text; ttl text; code text; info jsonb;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then raise exception 'This link is not valid any more'; end if;
  if p_kind not in ('ask', 'bid', 'buy') then raise exception 'Choose what you need'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Please write your name'; end if;
  ph := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  if length(ph) < 7 then raise exception 'Please write a phone or WhatsApp number we can reach you on'; end if;
  -- a brake on spam: a few per number per hour, a few hundred in all
  if (select count(*) from public.promo_leads where phone = ph and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from public.promo_leads where created_at > now() - interval '1 hour') >= 300 then
    raise exception 'We already have your message. We will contact you soon.';
  end if;
  select * into c from public.promo_cars where lot_id = p_lot;
  ttl := coalesce(c.snap ->> 'title', '');
  select * into l from public.lots where id = c.lot_id;
  if l.id is not null then
    info := jsonb_build_object('ref', upper(left(replace(l.id::text, '-', ''), 8)), 'lot_no', l.lot_no, 'venue', l.venue, 'auction_date', l.auction_date, 'closes_at', l.bid_deadline,
      'year', l.mfg_year, 'km', l.mileage_km, 'grade', l.grade, 'color', l.color, 'model_code', l.model_code, 'import_myr', c.snap -> 'import_myr', 'published_at', (select published_at from public.promo_settings));
  end if;
  select i.code into code from public.introducers i where i.code = upper(btrim(coalesce(p_ref, ''))) and i.status = 'approved';
  insert into public.promo_leads (lot_id, car_title, kind, name, company, phone, email, message, ref_code, car_info)
  values (case when c.lot_id is null then null else p_lot end, ttl, p_kind, left(btrim(p_name), 120), left(btrim(coalesce(p_company, '')), 160), left(ph, 24),
    left(btrim(coalesce(p_email, '')), 160), left(btrim(coalesce(p_message, '')), 1000), code, info);
end $$;

-- 6 staff: move an enquiry along
create or replace function public.promo_lead_set(p_id uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if p_status not in ('new', 'contacted', 'invited', 'closed') then raise exception 'Unknown status'; end if;
  update public.promo_leads set status = p_status, staff_note = left(coalesce(p_note, ''), 1000), handled_by = auth.uid() where id = p_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array['promo_publish(jsonb,text,text)', 'promo_link_get()', 'promo_link_new()', 'promo_lead_set(uuid,text,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['promo_get(text)', 'promo_car(text,uuid)', 'promo_lead_submit(text,uuid,text,text,text,text,text,text,text)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

select (select count(*) from public.promo_settings) as settings_row, (select length(token) from public.promo_settings) as token_length;
