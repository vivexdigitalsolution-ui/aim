-- 110: (1) the Recommend list link now ends by itself, and (2) the walk-in customer link (no login) with the margin inside the car price.
--   Needs migrations 107 and 109 first. Run in the Japan Auction project > SQL Editor. Safe to run again.
--   After the end time the page (and every car page) answers "this link has ended" with the WhatsApp number of that link, and sends no car or price.
--   The check is on the server, so changing the phone's clock does not bring a link back. A link made before this migration has no end time and keeps working until staff publish it again.

alter table public.promo_settings add column if not exists expires_at timestamptz;

-- 1 publish: with the hours the link works (1 to 720; staff page default 72)
drop function if exists public.promo_publish(jsonb, text, text);
create or replace function public.promo_publish(p_rows jsonb, p_intro text, p_whatsapp text, p_hours int default 72) returns int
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
  update public.promo_settings set intro = coalesce(left(p_intro, 600), ''), whatsapp = coalesce(left(regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), 20), ''),
    published_at = now(), updated_at = now(), expires_at = now() + make_interval(hours => greatest(1, least(coalesce(p_hours, 72), 720))) where id;
  return n;
end $$;

-- staff: add hours to the link (from the later of now and its end), or end it now (0 or less)
create or replace function public.promo_link_expiry(p_hours int) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare t timestamptz;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if coalesce(p_hours, 0) <= 0 then t := now();
  else select greatest(now(), coalesce(expires_at, now())) + make_interval(hours => least(p_hours, 720)) into t from public.promo_settings; end if;
  update public.promo_settings set expires_at = t, updated_at = now() where id;
  return t;
end $$;

create or replace function public.promo_link_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.promo_settings;
  return jsonb_build_object('token', s.token, 'intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at, 'expires_at', s.expires_at,
    'cars', (select count(*) from public.promo_cars c
      left join public.lots l on l.id = c.lot_id
      left join public.one_price_lots o on o.id = c.one_price_id
      where l.bid_deadline > now() or o.deadline > now() or (o.id is not null and o.deadline is null and o.source = 'asnet')));
end $$;

-- the visitor: an ended link answers only `expired` and our number
create or replace function public.promo_get(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.promo_settings;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then return null; end if;
  if s.expires_at is not null and s.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', s.whatsapp); end if;
  return jsonb_build_object('intro', s.intro, 'whatsapp', s.whatsapp, 'published_at', s.published_at, 'expires_at', s.expires_at,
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
  if s.expires_at is not null and s.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', s.whatsapp); end if;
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

-- an ended link takes no more enquiries (the latest version of promo_lead_submit, from 109, plus the end check)
create or replace function public.promo_lead_submit(p_token text, p_lot uuid, p_kind text, p_name text, p_company text, p_phone text, p_email text, p_message text, p_ref text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare s public.promo_settings; c public.promo_cars; l public.lots; o public.one_price_lots; ph text; ttl text; code text; info jsonb;
begin
  select * into s from public.promo_settings where token = p_token;
  if s.id is null then raise exception 'This link is not valid any more'; end if;
  if s.expires_at is not null and s.expires_at <= now() then raise exception 'This link has ended. Please contact us on WhatsApp.'; end if;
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

-- 2 the walk-in link: one customer, the cars of one model, the price with our margin inside (the margin itself is never sent out)
create table if not exists public.walkin_links (
  id uuid primary key default gen_random_uuid(),
  token text not null unique default md5(gen_random_uuid()::text) || md5(gen_random_uuid()::text),
  label text not null,                       -- the customer's name
  phone text not null default '',            -- the customer's WhatsApp number
  whatsapp text not null,                    -- our sales number: the buttons on the page go here
  model text not null default '',            -- what staff searched for, to remind them
  margin_mode text not null default 'pct' check (margin_mode in ('pct', 'amt')),
  margin_value numeric not null default 3,
  hours int not null default 48,
  expires_at timestamptz not null,
  opens int not null default 0,
  last_opened_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create table if not exists public.walkin_cars (
  link_id uuid not null references public.walkin_links (id) on delete cascade,
  lot_id uuid not null references public.lots (id) on delete cascade,
  snap jsonb not null,                       -- what the customer sees: title, year, km, grade, venue, car_myr, duty_myr, fees_myr, total_myr
  margin_myr numeric not null default 0,     -- staff only
  sort int not null default 0,
  primary key (link_id, lot_id)
);
create index if not exists walkin_links_created_idx on public.walkin_links (created_at desc);

alter table public.walkin_links enable row level security;
alter table public.walkin_cars enable row level security;
drop policy if exists walkin_links_staff on public.walkin_links;
create policy walkin_links_staff on public.walkin_links for select using (public.is_staff());
drop policy if exists walkin_cars_staff on public.walkin_cars;
create policy walkin_cars_staff on public.walkin_cars for select using (public.is_staff());
revoke all on public.walkin_links, public.walkin_cars from anon;
revoke insert, update, delete on public.walkin_links, public.walkin_cars from authenticated;

-- staff: make the link. Rows carry lot_id, title, year, km, grade, venue, car_myr, duty_myr, fees_myr, total_myr and margin_myr.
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
    if exists (select 1 from public.lots where lots.id = v_id) then
      insert into public.walkin_cars (link_id, lot_id, snap, margin_myr, sort)
      values (l.id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), n)
      on conflict (link_id, lot_id) do nothing;
      n := n + 1;
    end if;
  end loop;
  if n = 0 then raise exception 'No car to show'; end if;
  return jsonb_build_object('id', l.id, 'token', l.token, 'cars', n, 'expires_at', l.expires_at);
end $$;

-- staff: add hours to a walk-in link, or end it now (0 or less)
create or replace function public.walkin_link_expiry(p_id uuid, p_hours int) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare t timestamptz;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if coalesce(p_hours, 0) <= 0 then t := now();
  else select greatest(now(), expires_at) + make_interval(hours => least(p_hours, 720)) into t from public.walkin_links where id = p_id; end if;
  update public.walkin_links set expires_at = t where id = p_id;
  return t;
end $$;

-- the customer (no login): the list. Counts the visit for staff.
create or replace function public.walkin_get(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare w public.walkin_links;
begin
  select * into w from public.walkin_links where token = p_token;
  if w.id is null then return null; end if;
  if w.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', w.whatsapp); end if;
  update public.walkin_links set opens = opens + 1, last_opened_at = now() where id = w.id;
  return jsonb_build_object('label', w.label, 'whatsapp', w.whatsapp, 'expires_at', w.expires_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('lot_id', c.lot_id, 'closes_at', l.bid_deadline, 'photo', l.photos -> 0) || c.snap order by c.sort)
      from public.walkin_cars c join public.lots l on l.id = c.lot_id where c.link_id = w.id and l.bid_deadline > now()), '[]'::jsonb));
end $$;

create or replace function public.walkin_car(p_token text, p_lot uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w public.walkin_links; c public.walkin_cars; l public.lots;
begin
  select * into w from public.walkin_links where token = p_token;
  if w.id is null then return null; end if;
  if w.expires_at <= now() then return jsonb_build_object('expired', true, 'whatsapp', w.whatsapp); end if;
  select * into c from public.walkin_cars where link_id = w.id and lot_id = p_lot;
  select * into l from public.lots where id = p_lot and bid_deadline > now();
  if c.lot_id is null or l.id is null then return null; end if;
  return jsonb_build_object('label', w.label, 'whatsapp', w.whatsapp, 'expires_at', w.expires_at, 'lot_id', l.id, 'closes_at', l.bid_deadline, 'photos', l.photos,
    'brand', l.brand, 'model', l.model, 'grade', l.grade, 'interior_grade', l.interior_grade, 'year', l.mfg_year, 'km', l.mileage_km, 'cc', l.engine_cc,
    'transmission', l.transmission, 'fuel', l.fuel, 'drive', l.drive, 'color', l.color, 'equipment', l.equipment, 'venue', l.venue) || c.snap;
end $$;

do $$
declare f text;
begin
  foreach f in array array['promo_publish(jsonb,text,text,int)', 'promo_link_expiry(int)', 'promo_link_get()',
    'walkin_publish(text,text,text,int,text,text,numeric,jsonb)', 'walkin_link_expiry(uuid,int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['promo_get(text)', 'promo_car(text,uuid)', 'promo_lead_submit(text,uuid,text,text,text,text,text,text,text)', 'walkin_get(text)', 'walkin_car(text,uuid)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

select (select count(*) from public.walkin_links) as walkin_links, (select expires_at from public.promo_settings) as recommend_link_ends;
