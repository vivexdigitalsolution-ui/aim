-- 98: the order source "PAW-J stock" (replaces "Other"); shipping companies and ports are chosen from lists.
--
--   * Order came from: Our system, WhatsApp, Phone call, PAW-J stock. Existing "Other" becomes WhatsApp.
--   * Lists (Japan > Lists): shipping companies and ports of loading are created once and chosen on the car file. Nothing random can be typed.
--     The lists start from what is already in use (companies on shipments, the loading port in the invoice setup).
--
-- Run after 97, in the Japan Auction project > SQL Editor. Safe to run twice.

update public.car_files set source = 'whatsapp' where source = 'other';
alter table public.car_files drop constraint if exists car_files_source_check;
alter table public.car_files add constraint car_files_source_check check (source in ('system', 'whatsapp', 'phone', 'stock'));

create table if not exists public.jp_lists (
  id         uuid primary key default gen_random_uuid(),
  kind       text not null check (kind in ('company', 'port')),
  name       text not null check (btrim(name) <> ''),
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists jp_lists_unique on public.jp_lists (kind, lower(btrim(name)));
alter table public.jp_lists enable row level security;
drop policy if exists jp_lists_desk on public.jp_lists;
create policy jp_lists_desk on public.jp_lists for select to authenticated using (public.is_japan_desk());
revoke all on public.jp_lists from anon, authenticated;
grant select on public.jp_lists to authenticated;

insert into public.jp_lists (kind, name)
select 'company', btrim(x) from (select company x from public.car_shipments) q where btrim(coalesce(x, '')) <> ''
union select 'company', btrim(x) from (select party x from public.rate_card where item_key in ('land_transport', 'port_charges')) q where btrim(coalesce(x, '')) <> ''
union select 'port', btrim(x) from (select port x from public.car_shipments union select jsonb_array_elements_text(data -> 'loading_ports') from public.invoice_setup where id) q where btrim(coalesce(x, '')) <> ''
on conflict do nothing;

create or replace function public.jp_list_add(p_kind text, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v public.jp_lists; nm text := btrim(coalesce(p_name, ''));
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_kind not in ('company', 'port') then raise exception 'Unknown list'; end if;
  if nm = '' then raise exception 'Type a name'; end if;
  select * into v from public.jp_lists where kind = p_kind and lower(btrim(name)) = lower(nm);
  if v.id is not null then
    if v.active then raise exception '% is already in the list', v.name; end if;
    update public.jp_lists set active = true where id = v.id;
    return v.id;
  end if;
  insert into public.jp_lists (kind, name) values (p_kind, nm) returning id into v.id;
  return v.id;
end $$;

-- rename and/or hide. A renamed company or port follows into the shipments that used it. Hiding keeps what is already saved.
create or replace function public.jp_list_set(p_id uuid, p_name text, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare v public.jp_lists; nm text := btrim(coalesce(p_name, ''));
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into v from public.jp_lists where id = p_id for update;
  if v.id is null then raise exception 'Not found'; end if;
  if nm = '' then raise exception 'Type a name'; end if;
  if exists (select 1 from public.jp_lists where kind = v.kind and lower(btrim(name)) = lower(nm) and id <> v.id) then raise exception '% is already in the list', nm; end if;
  update public.jp_lists set name = nm, active = coalesce(p_active, active) where id = v.id;
  if nm <> v.name then
    if v.kind = 'company' then update public.car_shipments set company = nm where company = v.name;
    else update public.car_shipments set port = nm where port = v.name; end if;
  end if;
end $$;

-- as in 96, plus the lists
create or replace function public.jp_ship_save(p_file uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare old_ public.car_shipments; n public.car_shipments; o public.money_orders; s public.money_settings; eta_ date; new_eta date;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if not exists (select 1 from public.car_files where id = p_file) then raise exception 'File not found'; end if;
  select * into old_ from public.car_shipments where file_id = p_file for update;
  n.file_id := p_file;
  n.company := nullif(btrim(p ->> 'company'), ''); n.port := nullif(btrim(p ->> 'port'), '');
  n.vessel := nullif(btrim(p ->> 'vessel'), '');   n.bl_no := nullif(btrim(p ->> 'bl_no'), '');
  n.etd := nullif(p ->> 'etd', '')::date;           n.etd_month := coalesce((p ->> 'etd_month')::boolean, false) and n.etd is not null;
  n.eta := nullif(p ->> 'eta', '')::date;           n.eta_month := coalesce((p ->> 'eta_month')::boolean, false) and n.eta is not null;
  -- company and port are chosen from the lists (a value already saved on this car may stay)
  if n.company is not null then
    select l.name into n.company from public.jp_lists l where l.kind = 'company' and lower(l.name) = lower(n.company) and (l.active or lower(l.name) = lower(coalesce(old_.company, '')));
    if n.company is null then raise exception 'Choose the shipping company from the list: add it under Lists first'; end if;
  end if;
  if n.port is not null then
    select l.name into n.port from public.jp_lists l where l.kind = 'port' and lower(l.name) = lower(n.port) and (l.active or lower(l.name) = lower(coalesce(old_.port, '')));
    if n.port is null then raise exception 'Choose the port from the list: add it under Lists first'; end if;
  end if;
  if n.etd_month then n.etd := date_trunc('month', n.etd)::date; end if;
  if n.eta_month then n.eta := date_trunc('month', n.eta)::date; end if;
  if n.etd is not null and n.eta is not null and not n.etd_month and not n.eta_month and n.eta < n.etd then raise exception 'The arrival date is before the shipment date'; end if;
  insert into public.car_shipments (file_id, company, port, vessel, bl_no, etd, etd_month, eta, eta_month)
  values (n.file_id, n.company, n.port, n.vessel, n.bl_no, n.etd, n.etd_month, n.eta, n.eta_month)
  on conflict (file_id) do update set company = excluded.company, port = excluded.port, vessel = excluded.vessel, bl_no = excluded.bl_no,
    etd = excluded.etd, etd_month = excluded.etd_month, eta = excluded.eta, eta_month = excluded.eta_month, updated_at = now();

  -- keep the invoice in step. Only an exact date is an ETA there, and the balance is due before it.
  eta_ := case when old_.eta_month then null else old_.eta end;
  new_eta := case when n.eta_month then null else n.eta end;
  select * into s from public.money_settings where id;
  perform set_config('ship.sync', 'on', true);
  for o in select m.* from public.money_orders m join public.car_files f on m.file_id = f.id or (f.bid_id is not null and m.bid_id = f.bid_id)
            where f.id = p_file and m.kind = 'dealer' and m.status = 'open' for update of m loop
    if o.vessel is distinct from n.vessel or o.bl_no is distinct from n.bl_no or (new_eta is distinct from eta_ and o.eta is distinct from new_eta) then
      update public.money_orders set vessel = n.vessel, bl_no = n.bl_no,
        eta = case when new_eta is distinct from eta_ then new_eta else eta end,
        balance_due = case when new_eta is distinct from eta_ and o.eta is distinct from new_eta then new_eta - s.balance_before_eta else balance_due end
      where id = o.id;
      perform public.money_log(o.id, 'Shipment from the car file: ' || concat_ws(' · ', n.vessel, n.bl_no, 'ETA ' || public.car_eta_text(n.eta, n.eta_month)));
    end if;
  end loop;
  perform set_config('ship.sync', '', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array['jp_list_add(text,text)', 'jp_list_set(uuid,text,boolean)', 'jp_ship_save(uuid,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select not exists (select 1 from public.car_files where source = 'other') as no_other_source,
       to_regclass('public.jp_lists') is not null as lists_ready,
       (select prosrc like '%jp_lists%' from pg_proc where proname = 'jp_ship_save' and pronamespace = 'public'::regnamespace) as shipment_uses_lists,
       (select count(*) from public.jp_lists where kind = 'company') as companies_in_list,
       (select count(*) from public.jp_lists where kind = 'port') as ports_in_list;
