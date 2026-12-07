-- 96: Japan car files: our payments and cash flow, shipment, documents and port photos, and what the dealer sees of their car.
--
--   * Our payments: the winning price (on the car file) and each cost line get a due date, a paid date and a reference.
--   * Dealer payments stay on the invoice. Nothing is typed twice.
--   * Shipment (company, port, vessel, B/L, ETD, ETA) is on the car file and kept in step with the invoice. An exact ETA moves the balance due date.
--   * Documents (soft copies): the dealer opens them once the invoice deposit is received and confirmed. Port photos are not held.
--   * Original documents (DHL / EMS): can be marked sent, and the "Documents sent" step added, only once the whole invoice is received and confirmed.
--   * A hand-typed car file can be linked to a dealer account, so the dealer sees it.
--
-- Run after 95, in the Japan Auction project > SQL Editor. Safe to run twice.

-- ── 1. our payments ──
alter table public.car_files add column if not exists auction_due     date;
alter table public.car_files add column if not exists auction_paid_on date;
alter table public.car_files add column if not exists auction_ref     text;
alter table public.order_costs add column if not exists due_on   date;
alter table public.order_costs add column if not exists paid_on  date;
alter table public.order_costs add column if not exists paid_ref text;

create or replace function public.jp_pay_set(p_kind text, p_id uuid, p_due date, p_paid_on date, p_ref text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if p_paid_on is not null and p_paid_on > (now() at time zone 'Asia/Tokyo')::date then raise exception 'The paid date cannot be in the future'; end if;
  if p_kind = 'car' then
    update public.car_files set auction_due = p_due, auction_paid_on = p_paid_on, auction_ref = case when p_paid_on is not null then nullif(btrim(p_ref), '') end
     where id = p_id and result = 'won';
  elsif p_kind = 'cost' then
    update public.order_costs set due_on = p_due, paid_on = p_paid_on, paid_ref = case when p_paid_on is not null then nullif(btrim(p_ref), '') end
     where id = p_id and file_id is not null;
  else raise exception 'Unknown payment'; end if;
  if not found then raise exception 'This payment was not found'; end if;
end $$;

-- ── 2. the invoice of a car file, and what the money received allows ──
create or replace function public.car_money(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; c jsonb; live boolean; total numeric; net numeric; dep numeric;
begin
  select m.* into o from public.car_files f join public.money_orders m on m.file_id = f.id or (f.bid_id is not null and m.bid_id = f.bid_id)
   where f.id = p_file order by (m.status in ('open', 'completed')) desc, m.created_at desc limit 1;
  if o.id is null then return jsonb_build_object('invoice', false, 'soft_ok', false, 'paid_ok', false); end if;
  c := public.money_calc(o.id);
  total := (c ->> 'total')::numeric; net := (c ->> 'net')::numeric; dep := (c ->> 'deposit')::numeric;
  live := o.status in ('open', 'completed') and o.invoiced_on is not null and coalesce(total, 0) > 0;
  return jsonb_build_object('invoice', true, 'id', o.id, 'no', o.no, 'invoice_no', o.invoice_no, 'status', o.status, 'issued', o.invoiced_on is not null,
    'total', total, 'net', net, 'deposit', dep, 'deposit_left', c -> 'deposit_left', 'outstanding', c -> 'outstanding', 'waiting', c -> 'waiting',
    'deposit_due', o.deposit_due, 'balance_due', o.balance_due,
    'soft_ok', live and case when dep > 0 then net >= dep else net >= total end,      -- only confirmed money counts
    'paid_ok', live and net >= total);
end $$;
revoke all on function public.car_money(uuid) from public, anon, authenticated;

create or replace function public.jp_file_money(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return public.car_money(p_file);
end $$;

-- ── 3. cash flow across all cars ──
create or replace function public.jp_cash() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare today date := (now() at time zone 'Asia/Tokyo')::date; since date;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  since := today - 7;
  return jsonb_build_object('today', today, 'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.due nulls last, x.file_no, x.what) from (
    -- the winning price we owe the auction
    select 'car'::text as kind, f.id as id, 'out'::text as dir, f.id as file_id, f.no as file_no, concat_ws(' ', f.brand, f.model) as car,
           'car'::text as what, null::text as item_key, f.auction_house as party, f.won_price_jpy as amount, f.auction_due as due, f.auction_paid_on as paid_on, false as estimate, null::uuid as order_id
      from public.car_files f where f.result = 'won' and f.won_price_jpy > 0 and (f.auction_paid_on is null or f.auction_paid_on >= since)
    union all
    select 'cost', c.id, 'out', f.id, f.no, concat_ws(' ', f.brand, f.model), c.label, c.item_key, c.party, c.amount_jpy, c.due_on, c.paid_on, c.status = 'estimate', null
      from public.order_costs c join public.car_files f on f.id = c.file_id where c.amount_jpy > 0 and (c.paid_on is null or c.paid_on >= since)
    union all
    -- money that should come back
    select 'refund', c.id, 'in', f.id, f.no, concat_ws(' ', f.brand, f.model), c.label, c.item_key, c.party, c.refundable_jpy, c.refund_expected, c.refund_received, false, null
      from public.order_costs c join public.car_files f on f.id = c.file_id
     where c.refundable_jpy > 0 and (c.refund_status = 'waiting' or (c.refund_status = 'returned' and c.refund_received >= since))
    union all
    -- what dealers owe on issued invoices
    select 'dealer', m.id, 'in', f.id, f.no, m.car, d.what, null, m.party_name, d.amount, d.due, null, false, m.id
      from public.money_orders m
      left join public.car_files f on f.id = m.file_id or (m.bid_id is not null and f.bid_id = m.bid_id)
      cross join lateral (select public.money_calc(m.id) as c) k
      cross join lateral (values ('deposit', (k.c ->> 'deposit_left')::numeric, m.deposit_due),
                                 ('balance', (k.c ->> 'outstanding')::numeric - (k.c ->> 'deposit_left')::numeric, m.balance_due)) as d(what, amount, due)
     where m.kind = 'dealer' and m.currency = 'JPY' and m.status = 'open' and m.invoiced_on is not null and d.amount > 0
    union all
    select 'received', p.id, 'in', f.id, f.no, m.car, p.kind, null, m.party_name, p.amount, null, p.paid_on, false, m.id
      from public.money_payments p join public.money_orders m on m.id = p.order_id
      left join public.car_files f on f.id = m.file_id or (m.bid_id is not null and f.bid_id = m.bid_id)
     where m.kind = 'dealer' and m.currency = 'JPY' and p.status = 'confirmed' and p.kind <> 'refund' and p.paid_on >= since
  ) x), '[]'));
end $$;

-- ── 4. shipment ──
create table if not exists public.car_shipments (
  file_id           uuid primary key references public.car_files(id) on delete cascade,
  company           text,
  port              text,
  vessel            text,
  bl_no             text,
  etd               date,
  etd_month         boolean not null default false,      -- true: only the month is known (the date is its first day)
  eta               date,
  eta_month         boolean not null default false,
  courier           text check (courier in ('DHL', 'EMS', 'Other')),
  tracking_no       text,
  originals_sent_on date,
  updated_at        timestamptz not null default now()
);
alter table public.car_shipments enable row level security;
drop policy if exists car_shipments_desk on public.car_shipments;
create policy car_shipments_desk on public.car_shipments for select to authenticated using (public.is_japan_desk());
revoke all on public.car_shipments from anon, authenticated;
grant select on public.car_shipments to authenticated;

create or replace function public.car_eta_text(p date, p_month boolean) returns text language sql immutable as $$
  select case when p is null then 'not known yet' when p_month then to_char(p, 'FMMonth YYYY') else to_char(p, 'FMDD Mon YYYY') end $$;

-- the dealer hears when the arrival date changes, from whichever screen
create or replace function public.car_shipments_tell() returns trigger
language plpgsql security definer set search_path = public as $$
declare f public.car_files;
begin
  if tg_op = 'INSERT' and new.eta is null then return null; end if;
  if tg_op = 'UPDATE' and new.eta is not distinct from old.eta and new.eta_month = old.eta_month then return null; end if;
  select * into f from public.car_files where id = new.file_id;
  if f.ap_id is null then return null; end if;
  insert into public.notifications (user_id, kind, title, body, link)
  values (f.ap_id, 'order_stage', 'Arrival date: ' || concat_ws(' ', f.brand, f.model), 'Expected in Malaysia: ' || public.car_eta_text(new.eta, new.eta_month), '/orders');
  return null;
end $$;
drop trigger if exists car_shipments_tell_trg on public.car_shipments;
create trigger car_shipments_tell_trg after insert or update on public.car_shipments for each row execute function public.car_shipments_tell();

-- the invoice screen has vessel, ETA and B/L too: what is changed there reaches the car file
create or replace function public.money_orders_to_ship() returns trigger
language plpgsql security definer set search_path = public as $$
declare fid uuid; s public.car_shipments;
begin
  if coalesce(current_setting('ship.sync', true), '') = 'on' or new.kind <> 'dealer' then return null; end if;
  fid := coalesce(new.file_id, (select id from public.car_files where bid_id = new.bid_id));
  if fid is null then return null; end if;
  perform set_config('ship.sync', 'on', true);
  if tg_op = 'INSERT' then
    -- a new invoice order takes what the car file already knows
    select * into s from public.car_shipments where file_id = fid;
    if s.file_id is not null then
      update public.money_orders set vessel = coalesce(vessel, s.vessel), bl_no = coalesce(bl_no, s.bl_no), eta = coalesce(eta, case when not s.eta_month then s.eta end) where id = new.id;
    end if;
  elsif new.vessel is distinct from old.vessel or new.bl_no is distinct from old.bl_no or new.eta is distinct from old.eta then
    insert into public.car_shipments (file_id, vessel, bl_no, eta) values (fid, new.vessel, new.bl_no, new.eta)
    on conflict (file_id) do update set
      vessel = case when new.vessel is distinct from old.vessel then new.vessel else car_shipments.vessel end,
      bl_no = case when new.bl_no is distinct from old.bl_no then new.bl_no else car_shipments.bl_no end,
      eta = case when new.eta is distinct from old.eta then new.eta else car_shipments.eta end,
      eta_month = case when new.eta is distinct from old.eta then false else car_shipments.eta_month end,
      updated_at = now();
  end if;
  perform set_config('ship.sync', '', true);
  return null;
end $$;
drop trigger if exists money_orders_to_ship_trg on public.money_orders;
create trigger money_orders_to_ship_trg after insert or update on public.money_orders for each row execute function public.money_orders_to_ship();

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

-- the original documents go to the dealer only after all the money is in our account
create or replace function public.jp_originals_save(p_file uuid, p_courier text, p_tracking text, p_day date) returns void
language plpgsql security definer set search_path = public as $$
declare today date := (now() at time zone 'Asia/Tokyo')::date; note_ text;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if not exists (select 1 from public.car_files where id = p_file) then raise exception 'File not found'; end if;
  if p_day is null then
    update public.car_shipments set courier = null, tracking_no = null, originals_sent_on = null, updated_at = now() where file_id = p_file;
    delete from public.order_updates where file_id = p_file and stage = 'documents_sent';
    return;
  end if;
  if not (public.car_money(p_file) ->> 'paid_ok')::boolean then raise exception 'The full invoice amount is not yet received and confirmed: keep the original documents'; end if;
  if p_courier is null or p_courier not in ('DHL', 'EMS', 'Other') then raise exception 'Choose DHL, EMS or other'; end if;
  if btrim(coalesce(p_tracking, '')) = '' then raise exception 'Enter the tracking number'; end if;
  if p_day > today then raise exception 'The sending date cannot be in the future'; end if;
  insert into public.car_shipments (file_id, courier, tracking_no, originals_sent_on) values (p_file, p_courier, btrim(p_tracking), p_day)
  on conflict (file_id) do update set courier = excluded.courier, tracking_no = excluded.tracking_no, originals_sent_on = excluded.originals_sent_on, updated_at = now();
  note_ := 'Original documents sent by ' || case when p_courier = 'Other' then 'courier' else p_courier end || ', tracking ' || btrim(p_tracking);
  if exists (select 1 from public.order_updates where file_id = p_file and stage = 'documents_sent') then
    update public.order_updates set note = note_ where file_id = p_file and stage = 'documents_sent';
  else
    insert into public.order_updates (file_id, stage, note) values (p_file, 'documents_sent', note_);
  end if;
end $$;

create or replace function public.order_updates_originals_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if new.stage <> 'documents_sent' or auth.uid() is null then return new; end if;
  fid := coalesce(new.file_id, (select id from public.car_files where bid_id = new.bid_id));
  if fid is null or not (public.car_money(fid) ->> 'paid_ok')::boolean then
    raise exception 'The full invoice amount is not yet received and confirmed: keep the original documents';
  end if;
  return new;
end $$;
drop trigger if exists order_updates_originals_trg on public.order_updates;
create trigger order_updates_originals_trg before insert on public.order_updates for each row execute function public.order_updates_originals_guard();

-- as in 92, and a hand-typed order linked to a dealer account is told too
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
                          when 'at_port' then 'At the port in Japan' when 'shipped' then 'Shipped' when 'documents_sent' then 'Documents sent' when 'arrived' then 'Arrived in Malaysia'
                          when 'cleared' then 'Cleared customs' else 'Delivered' end;
  insert into public.notifications (user_id, kind, title, body, link, lot_id) values (who, 'order_stage', label || ': ' || coalesce(car, 'your car'), new.note, '/orders', lot);
  return null;
end $$;

-- ── 5. documents and port photos ──
create table if not exists public.car_docs (
  id             uuid primary key default gen_random_uuid(),
  file_id        uuid not null references public.car_files(id) on delete cascade,
  kind           text not null check (kind in ('export_cert', 'bl', 'inspection', 'auction_sheet', 'other', 'photo')),
  name           text not null check (btrim(name) <> ''),
  path           text not null unique,
  dealer_visible boolean not null default false,
  created_at     timestamptz not null default now(),
  created_name   text
);
create index if not exists idx_car_docs_file on public.car_docs (file_id, created_at);
alter table public.car_docs enable row level security;
drop policy if exists car_docs_desk on public.car_docs;
create policy car_docs_desk on public.car_docs for select to authenticated using (public.is_japan_desk());
revoke all on public.car_docs from anon, authenticated;
grant select on public.car_docs to authenticated;

-- one alert a day for each car and kind, however many files are added
create or replace function public.car_docs_tell(p_doc uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.car_docs; f public.car_files; car text; held boolean;
begin
  select * into d from public.car_docs where id = p_doc;
  if d.id is null or not d.dealer_visible then return; end if;
  select * into f from public.car_files where id = d.file_id;
  if f.ap_id is null then return; end if;
  car := concat_ws(' ', f.brand, f.model);
  held := d.kind <> 'photo' and not (public.car_money(f.id) ->> 'soft_ok')::boolean;
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
  values (f.ap_id, 'order_stage', case when d.kind = 'photo' then 'New port photos: ' else 'New document: ' end || car,
          case when d.kind = 'photo' then null when held then d.name || '. You can open it once your deposit is received.' else d.name end, '/orders',
          'car-' || case when d.kind = 'photo' then 'photo:' else 'doc:' end || f.id || ':' || public.money_today())
  on conflict (user_id, dedupe) do nothing;
end $$;
revoke all on function public.car_docs_tell(uuid) from public, anon, authenticated;

create or replace function public.car_doc_add(p_file uuid, p_kind text, p_name text, p_path text, p_visible boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if not exists (select 1 from public.car_files where id = p_file) then raise exception 'File not found'; end if;
  if coalesce(p_path, '') not like p_file::text || '/%' then raise exception 'Upload the file first'; end if;
  insert into public.car_docs (file_id, kind, name, path, dealer_visible, created_name)
  values (p_file, p_kind, btrim(p_name), p_path, coalesce(p_visible, false), public.money_who()) returning id into id_;
  perform public.car_docs_tell(id_);
  return id_;
end $$;

create or replace function public.car_doc_set(p_doc uuid, p_visible boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  update public.car_docs set dealer_visible = coalesce(p_visible, false) where id = p_doc;
  if not found then raise exception 'Document not found'; end if;
  perform public.car_docs_tell(p_doc);
end $$;

create or replace function public.car_doc_remove(p_doc uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  delete from public.car_docs where id = p_doc returning path into v;
  if v is null then raise exception 'Document not found'; end if;
  return v;
end $$;

-- the deposit is confirmed: say that the held documents can now be opened
create or replace function public.car_docs_open_tell() returns trigger
language plpgsql security definer set search_path = public as $$
declare f public.car_files;
begin
  if new.status <> 'confirmed' or (tg_op = 'UPDATE' and old.status = 'confirmed') then return null; end if;
  select c.* into f from public.money_orders m join public.car_files c on c.id = m.file_id or (m.bid_id is not null and c.bid_id = m.bid_id) where m.id = new.order_id limit 1;
  if f.id is null or f.ap_id is null or not (public.car_money(f.id) ->> 'soft_ok')::boolean then return null; end if;
  if not exists (select 1 from public.car_docs where file_id = f.id and dealer_visible and kind <> 'photo') then return null; end if;
  insert into public.notifications (user_id, kind, title, body, link, dedupe)
  values (f.ap_id, 'order_stage', 'Your documents can be opened: ' || concat_ws(' ', f.brand, f.model), 'Your deposit is received.', '/orders', 'car-open:' || f.id)
  on conflict (user_id, dedupe) do nothing;
  return null;
end $$;
drop trigger if exists car_docs_open_trg on public.money_payments;
create trigger car_docs_open_trg after insert or update of status on public.money_payments for each row execute function public.car_docs_open_tell();

create or replace function public.car_file_can_read(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_japan_desk() or (public.is_active_ap() and public.session_ok() and exists (
    select 1 from public.car_docs d join public.car_files f on f.id = d.file_id
     where d.path = p_path and d.dealer_visible and f.ap_id = auth.uid()
       and (d.kind = 'photo' or (public.car_money(f.id) ->> 'soft_ok')::boolean))) $$;

do $$ begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('car-files', 'car-files', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  drop policy if exists car_files_obj_read on storage.objects;
  create policy car_files_obj_read on storage.objects for select to authenticated using (bucket_id = 'car-files' and public.car_file_can_read(name));
  drop policy if exists car_files_obj_add on storage.objects;
  create policy car_files_obj_add on storage.objects for insert to authenticated with check (bucket_id = 'car-files' and (select public.is_japan_desk()));
  drop policy if exists car_files_obj_remove on storage.objects;
  create policy car_files_obj_remove on storage.objects for delete to authenticated using (bucket_id = 'car-files' and (select public.is_japan_desk()));
end $$;

-- ── 6. the dealer's own cars: only what they may know ──
create or replace function public.my_cars() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if not (public.is_active_ap() and public.session_ok()) then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', f.id, 'no', f.no, 'bid_id', f.bid_id, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'chassis_no', f.chassis_no, 'result', f.result, 'closed', f.closed_at is not null,
      'steps', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'stage', u.stage, 'note', u.note, 'created_at', u.created_at) order by u.created_at) from public.order_updates u where u.file_id = f.id), '[]'),
      'shipment', (select to_jsonb(s) - 'file_id' - 'company' - 'updated_at' from public.car_shipments s where s.file_id = f.id),
      'money', case when (m.m ->> 'issued')::boolean then jsonb_build_object('no', m.m -> 'invoice_no', 'outstanding', m.m -> 'outstanding', 'deposit_left', m.m -> 'deposit_left', 'deposit_due', m.m -> 'deposit_due', 'balance_due', m.m -> 'balance_due') end,
      'docs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'name', d.name, 'at', d.created_at,
                  'locked', d.kind <> 'photo' and not (m.m ->> 'soft_ok')::boolean,
                  'path', case when d.kind = 'photo' or (m.m ->> 'soft_ok')::boolean then d.path end) order by d.created_at)
                from public.car_docs d where d.file_id = f.id and d.dealer_visible), '[]')
    ) order by (f.closed_at is null) desc, f.created_at desc)
    from public.car_files f cross join lateral (select public.car_money(f.id) as m) m
    where f.ap_id = me and (f.result = 'won' or (f.bid_id is null and f.result = 'bidding'))), '[]');
end $$;

-- ── 7. link a hand-typed order to a dealer account ──
create or replace function public.jp_link_dealer(p_file uuid, p_email text) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.car_files; who public.profiles;
begin
  if not public.is_staff() then raise exception 'Only the sales staff link a dealer account' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file for update;
  if f.id is null then raise exception 'File not found'; end if;
  if f.bid_id is not null then raise exception 'This file came from a bid: it already has its dealer'; end if;
  if p_email is null then
    if exists (select 1 from public.money_orders where file_id = f.id and invoiced_on is not null) then raise exception 'The invoice is issued to this account: it stays linked'; end if;
    update public.car_files set ap_id = null where id = f.id;
    update public.money_orders set ap_id = null where file_id = f.id;
    return null;
  end if;
  select * into who from public.profiles where lower(email) = lower(btrim(p_email));
  if who.id is null then return null; end if;      -- no account yet: send an invitation
  if who.role <> 'ap_holder' then raise exception 'That email belongs to an account that is not a dealer'; end if;
  if f.ap_id is not null and f.ap_id <> who.id then raise exception 'This file is already linked to another account: unlink it first'; end if;
  update public.car_files set ap_id = who.id where id = f.id;
  update public.money_orders set ap_id = who.id, party_email = coalesce(party_email, who.email) where file_id = f.id and ap_id is null;
  return who.id;
end $$;

do $$
declare f text;
begin
  foreach f in array array['jp_pay_set(text,uuid,date,date,text)', 'jp_file_money(uuid)', 'jp_cash()', 'jp_ship_save(uuid,jsonb)', 'jp_originals_save(uuid,text,text,date)',
    'car_doc_add(uuid,text,text,text,boolean)', 'car_doc_set(uuid,boolean)', 'car_doc_remove(uuid)', 'car_file_can_read(text)', 'my_cars()', 'jp_link_dealer(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select to_regclass('public.car_shipments') is not null and to_regclass('public.car_docs') is not null as new_tables,
       not has_table_privilege('anon', 'public.car_docs', 'select') and not has_table_privilege('authenticated', 'public.car_docs', 'insert') as docs_closed,
       not has_function_privilege('anon', 'public.my_cars()', 'execute') and not has_function_privilege('authenticated', 'public.car_money(uuid)', 'execute') as helpers_locked,
       (select count(*) from pg_trigger where tgname in ('car_shipments_tell_trg', 'money_orders_to_ship_trg', 'order_updates_originals_trg', 'car_docs_open_trg')) = 4 as triggers_on,
       to_regclass('storage.buckets') is null or exists (select 1 from storage.buckets where id = 'car-files' and not public) as private_bucket;
