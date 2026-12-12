-- 136: the "At port" step becomes a full stage with its own page of checks.
--  * new fields on the car file: number plate / shaken (have or none), spare parts received, deregistration (done, date, by whom), VVR needed
--  * vessel booked date on the shipment
--  * files of a car go to R2 under  cars/<JP-0001>/<folder>/<file>  (port-photos, engine, documents ...). New document kinds.
--  * port_status(): what is done and what is missing; the checklist ticks of the port step follow it by themselves
--  * "At port" cannot be marked done until everything is done (also enforced here, not only on the screen)
--  * the pipeline loses "Shipment booked" and "Documents ready" (now inside At port) and gains "Bill of lading" and "Soft copy sent" after Shipped
--  * the file worker asks car_file_auth(path, write) so staff (write) and the dealer of the car (read, only what they may see) can use R2 paths
-- Run after 135. Safe to run twice. The file worker has to be deployed again (services/file-worker) after this.

-- ── 1. fields ──
alter table public.car_files add column if not exists plate_shaken text;
alter table public.car_files drop constraint if exists car_files_plate_shaken_check;
alter table public.car_files add constraint car_files_plate_shaken_check check (plate_shaken in ('have', 'none'));
alter table public.car_files add column if not exists spares     jsonb not null default '{}'::jsonb;     -- {spare_key|gear_knob|carpet|manual: 'none'|'avail'|'recv', saved: true}
alter table public.car_files add column if not exists dereg_done boolean not null default false;
alter table public.car_files add column if not exists dereg_on   date;
alter table public.car_files add column if not exists dereg_by   text;
alter table public.car_files add column if not exists vvr_needed boolean;
alter table public.car_shipments add column if not exists booked_on date;

-- ── 2. steps the dealer is told about: bill of lading received, soft copy sent ──
alter table public.order_updates drop constraint if exists order_updates_stage_check;
alter table public.order_updates add constraint order_updates_stage_check
  check (stage in ('deposit_paid', 'payment_due', 'paid', 'deregistered', 'at_port', 'shipped', 'bl_received', 'soft_sent', 'documents_sent', 'arrived', 'cleared', 'delivered'));

create or replace function public.order_update_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.bids; f public.car_files; car text; label text; who uuid; lot uuid;
begin
  if new.bid_id is null then
    select * into f from public.car_files where id = new.file_id;
    who := f.ap_id; car := concat_ws(' ', f.brand, f.model); lot := f.lot_id;
  else
    select * into b from public.bids where id = new.bid_id;
    who := b.ap_id; lot := b.lot_id;
    select brand || ' ' || model into car from public.lots where id = b.lot_id;
  end if;
  if who is null then return null; end if;      -- no account to tell
  label := case new.stage when 'deposit_paid' then 'Deposit received' when 'payment_due' then 'Payment due' when 'paid' then 'Payment received' when 'deregistered' then 'Deregistered in Japan'
                          when 'at_port' then 'At the port in Japan' when 'shipped' then 'Shipped' when 'bl_received' then 'Bill of lading received' when 'soft_sent' then 'Soft copy documents sent'
                          when 'documents_sent' then 'Documents sent' when 'arrived' then 'Arrived in Malaysia' when 'cleared' then 'Cleared customs' else 'Delivered' end;
  insert into public.notifications (user_id, kind, title, body, link, lot_id) values (who, 'order_stage', label || ': ' || coalesce(car, 'your car'), new.note, '/orders', lot);
  return null;
end $$;

-- ── 3. document kinds ──
alter table public.car_docs drop constraint if exists car_docs_kind_check;
alter table public.car_docs add constraint car_docs_kind_check
  check (kind in ('export_cert', 'bl', 'inspection', 'auction_sheet', 'other', 'photo', 'engine_photo', 'export_cert_en', 'export_cert_ja', 'reg_record_en', 'reg_record_ja', 'vvr'));

-- ── 4. what the port step still needs ──
create or replace function public.port_status(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f public.car_files; s public.car_shipments;
  photos int; engine_photos int; en_ int; ej_ int; rn_ int; rj_ int; vv_ int; vessel_ boolean; docs_ boolean; dereg_ boolean;
begin
  select * into f from public.car_files where id = p_file;
  if f.id is null then return null; end if;
  select * into s from public.car_shipments where file_id = p_file;
  select count(*) filter (where kind = 'photo'), count(*) filter (where kind = 'engine_photo'), count(*) filter (where kind = 'export_cert_en'), count(*) filter (where kind = 'export_cert_ja'),
         count(*) filter (where kind = 'reg_record_en'), count(*) filter (where kind = 'reg_record_ja'), count(*) filter (where kind = 'vvr')
    into photos, engine_photos, en_, ej_, rn_, rj_, vv_ from public.car_docs where file_id = p_file;
  vessel_ := s.file_id is not null and s.company is not null and nullif(btrim(coalesce(s.vessel, '')), '') is not null and s.etd is not null and s.eta is not null and s.booked_on is not null;
  docs_ := en_ > 0 and ej_ > 0 and rn_ > 0 and rj_ > 0 and (not coalesce(f.vvr_needed, false) or vv_ > 0);
  dereg_ := f.plate_shaken = 'none' or (f.plate_shaken = 'have' and f.dereg_done and f.dereg_on is not null and nullif(btrim(coalesce(f.dereg_by, '')), '') is not null);
  return jsonb_build_object(
    'photos', photos > 0, 'photo_n', photos,
    'engine', nullif(btrim(coalesce(f.engine_no, '')), '') is not null and engine_photos > 0, 'engine_photo_n', engine_photos,
    'spares', coalesce((f.spares ->> 'saved')::boolean, false),
    'dereg', dereg_, 'plate_known', f.plate_shaken is not null,
    'vessel', vessel_,
    'docs', docs_, 'doc_n', jsonb_build_object('export_cert_en', en_, 'export_cert_ja', ej_, 'reg_record_en', rn_, 'reg_record_ja', rj_, 'vvr', vv_),
    'ok', photos > 0 and nullif(btrim(coalesce(f.engine_no, '')), '') is not null and engine_photos > 0 and coalesce((f.spares ->> 'saved')::boolean, false) and dereg_ and vessel_ and docs_);
end $$;
revoke all on function public.port_status(uuid) from public, anon;
grant execute on function public.port_status(uuid) to authenticated;

-- the checklist ticks of the port step follow the data (the same ticks the to-do list and the pipeline read)
create or replace function public.port_sync(p_file uuid) returns void
language plpgsql security definer set search_path = public as $$
declare st jsonb; r int; k text;
begin
  select round into r from public.car_files where id = p_file;
  if r is null then return; end if;
  st := public.port_status(p_file);
  foreach k in array array['photos', 'engine', 'spares', 'dereg', 'vessel', 'docs'] loop
    if (st ->> k)::boolean then insert into public.car_task_ticks (file_id, round, task) values (p_file, r, 'port.' || k) on conflict do nothing;
    else delete from public.car_task_ticks where file_id = p_file and round = r and task = 'port.' || k; end if;
  end loop;
end $$;
revoke all on function public.port_sync(uuid) from public, anon, authenticated;

create or replace function public.port_sync_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  fid := case when tg_table_name = 'car_files' then coalesce(new.id, old.id) else coalesce(new.file_id, old.file_id) end;
  perform public.port_sync(fid);
  return null;
end $$;
revoke all on function public.port_sync_trg() from public, anon, authenticated;
drop trigger if exists port_sync_docs_trg on public.car_docs;
create trigger port_sync_docs_trg after insert or delete on public.car_docs for each row execute function public.port_sync_trg();
drop trigger if exists port_sync_ship_trg on public.car_shipments;
create trigger port_sync_ship_trg after insert or update on public.car_shipments for each row execute function public.port_sync_trg();
drop trigger if exists port_sync_file_trg on public.car_files;
create trigger port_sync_file_trg after update of engine_no, plate_shaken, spares, dereg_done, dereg_on, dereg_by, vvr_needed on public.car_files for each row execute function public.port_sync_trg();

-- At port cannot be marked until everything is done
create or replace function public.order_updates_port_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare fid uuid; st jsonb; miss text[] := '{}';
begin
  if new.stage <> 'at_port' or auth.uid() is null then return new; end if;
  fid := coalesce(new.file_id, (select id from public.car_files where bid_id = new.bid_id));
  if fid is null then return new; end if;
  st := public.port_status(fid);
  if not (st ->> 'photos')::boolean then miss := miss || 'port photos'; end if;
  if not (st ->> 'engine')::boolean then miss := miss || 'engine number and its photo'; end if;
  if not (st ->> 'spares')::boolean then miss := miss || 'spare key, gear knob, carpet and manual book'; end if;
  if not (st ->> 'plate_known')::boolean then miss := miss || 'number plate / shaken (have or none)';
  elsif not (st ->> 'dereg')::boolean then miss := miss || 'number plate and shaken deregistration'; end if;
  if not (st ->> 'vessel')::boolean then miss := miss || 'vessel booked'; end if;
  if not (st ->> 'docs')::boolean then miss := miss || 'car documents'; end if;
  if array_length(miss, 1) > 0 then raise exception 'Not ready for "At port". Still missing: %', array_to_string(miss, ', '); end if;
  return new;
end $$;
revoke all on function public.order_updates_port_guard() from public, anon, authenticated;
drop trigger if exists order_updates_port_trg on public.order_updates;
create trigger order_updates_port_trg before insert on public.order_updates for each row execute function public.order_updates_port_guard();

-- ── 5. saving each part ──
create or replace function public.port_save_engine(p_file uuid, p_engine_no text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p_engine_no, '')), '') is null then raise exception 'Type the engine number'; end if;
  update public.car_files set engine_no = btrim(p_engine_no) where id = p_file;
  if not found then raise exception 'File not found'; end if;
end $$;

create or replace function public.port_save_spares(p_file uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}'::jsonb;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  foreach k in array array['spare_key', 'gear_knob', 'carpet', 'manual'] loop
    if coalesce(p ->> k, '') not in ('none', 'avail', 'recv') then raise exception 'Choose for every item: not available, available, or received'; end if;
    v := v || jsonb_build_object(k, p ->> k);
  end loop;
  update public.car_files set spares = v || '{"saved": true}'::jsonb where id = p_file;
  if not found then raise exception 'File not found'; end if;
end $$;

create or replace function public.port_save_dereg(p_file uuid, p_plate_shaken text, p_done boolean, p_on date, p_by text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_plate_shaken not in ('have', 'none') then raise exception 'Choose have or don''t have'; end if;
  if p_plate_shaken = 'have' and coalesce(p_done, false) and (p_on is null or nullif(btrim(coalesce(p_by, '')), '') is null) then raise exception 'Give the date and who did the deregistration'; end if;
  update public.car_files set plate_shaken = p_plate_shaken,
      dereg_done = case when p_plate_shaken = 'have' then coalesce(p_done, false) else false end,
      dereg_on = case when p_plate_shaken = 'have' and coalesce(p_done, false) then p_on end,
      dereg_by = case when p_plate_shaken = 'have' and coalesce(p_done, false) then btrim(p_by) end
    where id = p_file;
  if not found then raise exception 'File not found'; end if;
end $$;

create or replace function public.port_save_vessel(p_file uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare cur jsonb; booked date := nullif(p ->> 'booked_on', '')::date;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p ->> 'company', '')), '') is null then raise exception 'Choose the logistics company'; end if;
  if nullif(btrim(coalesce(p ->> 'vessel', '')), '') is null then raise exception 'Type the vessel name'; end if;
  if nullif(p ->> 'etd', '') is null or nullif(p ->> 'eta', '') is null then raise exception 'Enter the ETD and the ETA'; end if;
  if booked is null then raise exception 'Enter the date the vessel was booked'; end if;
  -- what the shipment already holds (port, B/L number) is kept; only what is sent changes
  select coalesce(to_jsonb(s) - 'file_id' - 'updated_at' - 'booked_on' - 'courier' - 'tracking_no' - 'originals_sent_on', '{}'::jsonb) into cur from public.car_shipments s where s.file_id = p_file;
  perform public.jp_ship_save(p_file, coalesce(cur, '{}'::jsonb) || (p - 'booked_on'));
  update public.car_shipments set booked_on = booked where file_id = p_file;
end $$;

create or replace function public.car_doc_add_r2(p_file uuid, p_kind text, p_name text, p_path text, p_visible boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.car_files; id_ uuid;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file;
  if f.id is null then raise exception 'File not found'; end if;
  if coalesce(p_path, '') not like 'cars/' || f.no || '/%' then raise exception 'Upload the file first'; end if;
  insert into public.car_docs (file_id, kind, name, path, dealer_visible, created_name)
  values (p_file, p_kind, btrim(p_name), p_path, coalesce(p_visible, false), public.money_who()) returning id into id_;
  perform public.car_docs_tell(id_);
  return id_;
end $$;

-- ── 6. who may use an R2 path of a car ──
create or replace function public.car_file_auth(p_path text, p_write boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare f public.car_files;
begin
  if coalesce(p_path, '') !~ '^cars/[A-Za-z0-9-]{3,20}/[a-z0-9-]{1,40}/[A-Za-z0-9._-]{1,120}$' then return false; end if;
  select * into f from public.car_files where no = split_part(p_path, '/', 2);
  if f.id is null then return false; end if;
  if public.is_japan_desk() then return true; end if;
  if p_write then return false; end if;
  -- the dealer of this car: only a file staff made visible; papers only once the deposit is in (as in my_cars)
  return public.is_active_ap() and public.session_ok() and f.ap_id = auth.uid()
     and exists (select 1 from public.car_docs d where d.file_id = f.id and d.path = p_path and d.dealer_visible
                   and (d.kind = 'photo' or (public.car_money(f.id) ->> 'soft_ok')::boolean));
end $$;

do $$
declare x text;
begin
  foreach x in array array['port_save_engine(uuid,text)', 'port_save_spares(uuid,jsonb)', 'port_save_dereg(uuid,text,boolean,date,text)', 'port_save_vessel(uuid,jsonb)', 'car_doc_add_r2(uuid,text,text,text,boolean)', 'car_file_auth(text,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', x);
    execute format('grant execute on function public.%s to authenticated', x);
  end loop;
end $$;

-- ── 7. the cars already in the system: ticks follow the data ──
select public.port_sync(id) from public.car_files where result = 'won';

notify pgrst, 'reload schema';

select (select count(*) from public.car_files where result = 'won') as won_cars, to_regprocedure('public.port_status(uuid)') is not null as status_ready,
       to_regprocedure('public.car_file_auth(text,boolean)') is not null as auth_ready;
