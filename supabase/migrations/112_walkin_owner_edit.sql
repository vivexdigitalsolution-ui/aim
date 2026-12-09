-- 112: walk-in links belong to the staff who made them; add or remove cars on a link that is already shared.
--   Needs migrations 110 and 111 first. Run in the Japan Auction project > SQL Editor. Safe to run again.
--   Staff see only their own links. Admin sees all, with the name of who made each. Old links with no owner are admin-only.

drop policy if exists walkin_links_staff on public.walkin_links;
drop policy if exists walkin_links_own on public.walkin_links;
create policy walkin_links_own on public.walkin_links for select to authenticated using (public.is_admin() or (public.is_staff() and created_by = auth.uid()));
drop policy if exists walkin_cars_staff on public.walkin_cars;
drop policy if exists walkin_cars_own on public.walkin_cars;
create policy walkin_cars_own on public.walkin_cars for select to authenticated
  using (exists (select 1 from public.walkin_links w where w.id = walkin_cars.link_id and (public.is_admin() or (public.is_staff() and w.created_by = auth.uid()))));

-- staff: the links they may see, with the car count and who made it
create or replace function public.walkin_links_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  return coalesce((select jsonb_agg(to_jsonb(w) || jsonb_build_object(
      'cars', (select count(*) from public.walkin_cars c where c.link_id = w.id),
      'mine', w.created_by = auth.uid(),
      'made_by', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email, 'unknown'))
    order by w.created_at desc)
    from (select * from public.walkin_links where public.is_admin() or created_by = auth.uid() order by created_at desc limit 100) w
    left join public.profiles p on p.id = w.created_by), '[]'::jsonb);
end $$;

-- the end time: only the owner or admin
create or replace function public.walkin_link_expiry(p_id uuid, p_hours int) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare t timestamptz;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if not exists (select 1 from public.walkin_links where id = p_id and (public.is_admin() or created_by = auth.uid())) then raise exception 'This link belongs to another staff member'; end if;
  if coalesce(p_hours, 0) <= 0 then t := now();
  else select greatest(now(), expires_at) + make_interval(hours => least(p_hours, 720)) into t from public.walkin_links where id = p_id; end if;
  update public.walkin_links set expires_at = t where id = p_id;
  return t;
end $$;

-- staff: change the cars on a shared link. p_add has the same rows as walkin_publish (lot_id, kind, title, ... margin_myr); p_remove has car ids (the id in the car page address).
create or replace function public.walkin_update(p_id uuid, p_add jsonb, p_remove uuid[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; v_id uuid; n int := 0; s int; left_n int;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if not exists (select 1 from public.walkin_links where id = p_id and (public.is_admin() or created_by = auth.uid())) then raise exception 'This link belongs to another staff member'; end if;
  if coalesce(array_length(p_remove, 1), 0) > 0 then delete from public.walkin_cars where link_id = p_id and car_key = any (p_remove); end if;
  select coalesce(max(sort), -1) + 1 into s from public.walkin_cars where link_id = p_id;
  if p_add is not null and jsonb_typeof(p_add) = 'array' then
    for r in select * from jsonb_array_elements(p_add) loop
      v_id := (r ->> 'lot_id')::uuid;
      if coalesce(r ->> 'kind', 'bid') = 'one_price' then
        if exists (select 1 from public.one_price_lots where one_price_lots.id = v_id) then
          insert into public.walkin_cars (link_id, one_price_id, snap, margin_myr, sort)
          values (p_id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), s + n) on conflict (link_id, car_key) do nothing;
          n := n + 1;
        end if;
      elsif exists (select 1 from public.lots where lots.id = v_id) then
        insert into public.walkin_cars (link_id, lot_id, snap, margin_myr, sort)
        values (p_id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), s + n) on conflict (link_id, car_key) do nothing;
        n := n + 1;
      end if;
    end loop;
  end if;
  select count(*) into left_n from public.walkin_cars where link_id = p_id;
  if left_n = 0 then raise exception 'A link needs at least one car. End the link instead.'; end if;
  return jsonb_build_object('cars', left_n, 'added', n);
end $$;

-- the person who makes a link is its owner
create or replace function public.walkin_publish(p_label text, p_phone text, p_whatsapp text, p_hours int, p_model text, p_mode text, p_value numeric, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n int := 0; r jsonb; v_id uuid; l public.walkin_links;
begin
  if not public.is_staff() then raise exception 'Staff only'; end if;
  if length(btrim(coalesce(p_label, ''))) < 2 then raise exception 'Type the customer''s name'; end if;
  if length(regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g')) < 8 then raise exception 'Type our WhatsApp number first, so the customer can reach us'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'No car to show'; end if;
  insert into public.walkin_links (label, phone, whatsapp, model, margin_mode, margin_value, hours, expires_at, created_by)
  values (left(btrim(p_label), 120), left(regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g'), 24), left(regexp_replace(p_whatsapp, '[^0-9]', '', 'g'), 20), left(coalesce(p_model, ''), 160),
    case when p_mode = 'amt' then 'amt' else 'pct' end, coalesce(p_value, 0), greatest(1, least(coalesce(p_hours, 48), 720)),
    now() + make_interval(hours => greatest(1, least(coalesce(p_hours, 48), 720))), auth.uid())
  returning * into l;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_id := (r ->> 'lot_id')::uuid;
    if coalesce(r ->> 'kind', 'bid') = 'one_price' then
      if exists (select 1 from public.one_price_lots where one_price_lots.id = v_id) then
        insert into public.walkin_cars (link_id, one_price_id, snap, margin_myr, sort)
        values (l.id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), n) on conflict (link_id, car_key) do nothing;
        n := n + 1;
      end if;
    elsif exists (select 1 from public.lots where lots.id = v_id) then
      insert into public.walkin_cars (link_id, lot_id, snap, margin_myr, sort)
      values (l.id, v_id, r - 'lot_id' - 'margin_myr', coalesce((r ->> 'margin_myr')::numeric, 0), n) on conflict (link_id, car_key) do nothing;
      n := n + 1;
    end if;
  end loop;
  if n = 0 then raise exception 'No car to show'; end if;
  return jsonb_build_object('id', l.id, 'token', l.token, 'cars', n, 'expires_at', l.expires_at);
end $$;

do $$
declare f text;
begin
  foreach f in array array['walkin_links_list()', 'walkin_link_expiry(uuid,int)', 'walkin_update(uuid,jsonb,uuid[])', 'walkin_publish(text,text,text,int,text,text,numeric,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

select (select count(*) from public.walkin_links) as links, (select count(*) from public.walkin_links where created_by is null) as links_without_owner;
