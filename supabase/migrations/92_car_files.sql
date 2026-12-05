-- 92: Japan car files. One file per car, from an app bid or typed in by hand (phone, WhatsApp, other source), with its order steps.
--
--   * A file made from a bid takes its amounts and result FROM the bid and stays in step with it. Change them on Bid orders / Order costing.
--   * A hand-typed file holds its own amounts and result.
--   * A won bid gets its file by itself. Staff can open one earlier from Bid orders.
--   * Order steps are the same list the dealer already sees on a won bid, with three more steps.
--   * Staff only. Dealers see nothing here (they keep seeing the steps of their own bids).
--
-- Run after 91. Safe to run twice.

create sequence if not exists public.car_file_seq;
create or replace function public.car_file_no() returns text language plpgsql security definer set search_path = public as $$
declare v text := nextval('public.car_file_seq')::text;
begin return 'JP-' || lpad(v, greatest(4, length(v)), '0'); end $$;
revoke all on function public.car_file_no() from public, anon;
grant execute on function public.car_file_no() to authenticated;

create table if not exists public.car_files (
  id             uuid primary key default gen_random_uuid(),
  no             text not null unique default public.car_file_no(),
  source         text not null check (source in ('system', 'whatsapp', 'phone', 'other')),
  bid_id         uuid unique references public.bids(id) on delete set null,
  lot_id         uuid references public.lots(id) on delete set null,       -- the car list is cleared after the auction: the details below are the file's own copy
  ap_id          uuid references public.profiles(id) on delete set null,
  party_name     text not null check (btrim(party_name) <> ''),
  party_phone    text,
  salesperson_id uuid references public.profiles(id) on delete set null,
  brand          text not null check (btrim(brand) <> ''),
  model          text not null check (btrim(model) <> ''),
  mfg_year       int check (mfg_year between 1950 and 2100),
  grade          text,
  color          text,
  chassis_no     text,
  mileage_km     int check (mileage_km >= 0),
  auction_house  text,
  lot_no         text,
  auction_date   date,
  offer_jpy      numeric(12,0) check (offer_jpy > 0),                       -- the dealer's most
  deal_basis     text not null default 'bid_plus_fixed' check (deal_basis in ('bid_plus_fixed', 'cif')),
  sees_won_price boolean not null default false,
  result         text not null default 'bidding' check (result in ('bidding', 'won', 'lost', 'cancelled')),
  won_price_jpy  numeric(12,0) check (won_price_jpy > 0),
  deposit_jpy    numeric(12,0) check (deposit_jpy >= 0),                    -- asked for, as agreed with this dealer
  note           text,
  closed_at      timestamptz,
  created_by     uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint car_files_won_has_price check (result <> 'won' or won_price_jpy is not null)
);
create index if not exists idx_car_files_open on public.car_files (created_at desc) where closed_at is null;

alter table public.car_files enable row level security;
drop policy if exists car_files_staff on public.car_files;
create policy car_files_staff on public.car_files for all to authenticated using (public.is_staff()) with check (public.is_staff());
revoke all on public.car_files from anon, authenticated;
grant select, insert, update on public.car_files to authenticated;          -- no delete: an order that falls through is cancelled

-- what a file made from a bid takes from the bid can only be changed through the bid
create or replace function public.car_files_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare system_ boolean := coalesce(current_setting('car.sync', true), '') = 'on';
begin
  if tg_op = 'INSERT' then
    if new.bid_id is not null and not system_ then raise exception 'Open the file from the bid order'; end if;
    return new;
  end if;
  new.updated_at := now();
  if new.no is distinct from old.no then raise exception 'The file number cannot change'; end if;
  if system_ then return new; end if;
  if new.bid_id is distinct from old.bid_id and new.bid_id is not null then raise exception 'A file cannot be moved to another bid'; end if;
  if old.bid_id is not null and new.bid_id is not null and (
       new.offer_jpy is distinct from old.offer_jpy or new.deal_basis is distinct from old.deal_basis or new.sees_won_price is distinct from old.sees_won_price
       or new.result is distinct from old.result or new.won_price_jpy is distinct from old.won_price_jpy or (new.ap_id is distinct from old.ap_id and (new.ap_id is not null or exists (select 1 from public.profiles where id = old.ap_id)))     -- empty only when that account is gone
       or new.source is distinct from old.source) then
    raise exception 'These come from the bid order: change them there';
  end if;
  return new;
end $$;
drop trigger if exists car_files_guard_trg on public.car_files;
create trigger car_files_guard_trg before insert or update on public.car_files for each row execute function public.car_files_guard();

-- make the file of a bid (once), and keep it in step
create or replace function public.car_file_make(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; b public.bids; l public.lots; p public.profiles;
begin
  select id into v from public.car_files where bid_id = p_bid;
  if v is not null then return v; end if;
  select * into b from public.bids where id = p_bid;
  if b.id is null then raise exception 'Bid not found'; end if;
  select * into l from public.lots where id = b.lot_id;
  select * into p from public.profiles where id = b.ap_id;
  perform set_config('car.sync', 'on', true);
  insert into public.car_files (source, bid_id, lot_id, ap_id, party_name, party_phone, brand, model, mfg_year, grade, color, chassis_no, mileage_km, auction_house, lot_no, auction_date,
                                offer_jpy, deal_basis, sees_won_price, result, won_price_jpy)
  values ('system', b.id, b.lot_id, b.ap_id, coalesce(nullif(btrim(p.company_name), ''), nullif(btrim(p.contact_name), ''), p.email, 'Dealer'), p.phone,
          coalesce(nullif(btrim(l.brand), ''), 'Car'), coalesce(nullif(btrim(l.model), ''), 'from a bid'), case when l.mfg_year between 1950 and 2100 then l.mfg_year end,
          l.grade, l.color, l.chassis_no, case when l.mileage_km >= 0 then l.mileage_km end, l.venue, l.lot_no::text, l.auction_date,
          nullif(coalesce(b.offer_jpy, b.max_bid_jpy), 0), b.deal_basis, b.show_won_price,
          case when b.status = 'won' then 'won' when b.status = 'lost' then 'lost' when b.status in ('cancelled', 'rejected') then 'cancelled' else 'bidding' end,
          case when b.status = 'won' then b.final_price_jpy end)
  returning id into v;
  perform set_config('car.sync', '', true);
  update public.order_updates set file_id = v where bid_id = b.id and file_id is null;
  return v;
end $$;
revoke all on function public.car_file_make(uuid) from public, anon, authenticated;

create or replace function public.car_file_from_bid(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Staff only' using errcode = '42501'; end if;
  if exists (select 1 from public.bids where id = p_bid and status in ('cancelled', 'rejected')) and not exists (select 1 from public.car_files where bid_id = p_bid) then
    raise exception 'This bid was cancelled or rejected';
  end if;
  return public.car_file_make(p_bid);
end $$;
revoke all on function public.car_file_from_bid(uuid) from public, anon;
grant execute on function public.car_file_from_bid(uuid) to authenticated;

create or replace function public.car_files_follow_bid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('car.sync', 'on', true);
  update public.car_files set
      offer_jpy = nullif(coalesce(new.offer_jpy, new.max_bid_jpy), 0), deal_basis = new.deal_basis, sees_won_price = new.show_won_price,
      result = case when new.status = 'won' then 'won' when new.status = 'lost' then 'lost' when new.status in ('cancelled', 'rejected') then 'cancelled' else 'bidding' end,
      won_price_jpy = case when new.status = 'won' then new.final_price_jpy end
    where bid_id = new.id;
  perform set_config('car.sync', '', true);
  if new.status = 'won' and old.status is distinct from 'won' then perform public.car_file_make(new.id); end if;
  return null;
end $$;

-- ── order steps: the same list for a bid and for a car file ──
alter table public.order_updates add column if not exists file_id uuid references public.car_files(id) on delete cascade;
alter table public.order_updates alter column bid_id drop not null;
alter table public.order_updates drop constraint if exists order_updates_has_order;
alter table public.order_updates add constraint order_updates_has_order check (bid_id is not null or file_id is not null);
alter table public.order_updates drop constraint if exists order_updates_stage_check;
alter table public.order_updates add constraint order_updates_stage_check
  check (stage in ('deposit_paid', 'payment_due', 'paid', 'deregistered', 'at_port', 'shipped', 'documents_sent', 'arrived', 'cleared', 'delivered'));
create index if not exists idx_order_updates_file on public.order_updates (file_id, created_at);

create or replace function public.order_updates_link() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- a step belongs to the file and to its bid, whichever screen it was added from
  if new.file_id is not null then
    select bid_id into new.bid_id from public.car_files where id = new.file_id;
  elsif new.bid_id is not null then
    select id into new.file_id from public.car_files where bid_id = new.bid_id;
  end if;
  return new;
end $$;
drop trigger if exists order_updates_link_trg on public.order_updates;
create trigger order_updates_link_trg before insert on public.order_updates for each row execute function public.order_updates_link();

create or replace function public.order_update_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.bids; car text; label text;
begin
  if new.bid_id is null then return null; end if;      -- a hand-typed order: the dealer has no screen for it yet
  select * into b from public.bids where id = new.bid_id;
  select brand || ' ' || model into car from public.lots where id = b.lot_id;
  label := case new.stage when 'deposit_paid' then 'Deposit received' when 'payment_due' then 'Payment due' when 'paid' then 'Payment received' when 'deregistered' then 'Deregistered in Japan'
                          when 'at_port' then 'At the port in Japan' when 'shipped' then 'Shipped' when 'documents_sent' then 'Documents sent' when 'arrived' then 'Arrived in Malaysia'
                          when 'cleared' then 'Cleared customs' else 'Delivered' end;
  insert into public.notifications (user_id, kind, title, body, link, lot_id) values (b.ap_id, 'order_stage', label || ': ' || coalesce(car, 'your car'), new.note, '/orders', b.lot_id);
  return null;
end $$;

drop trigger if exists car_files_follow_bid_trg on public.bids;
create trigger car_files_follow_bid_trg after update on public.bids for each row execute function public.car_files_follow_bid();

-- a bid that is removed must not take the file's history with it
create or replace function public.car_files_keep_steps() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.order_updates set bid_id = null where bid_id = old.id and file_id is not null;
  return old;
end $$;
drop trigger if exists car_files_keep_steps_trg on public.bids;
create trigger car_files_keep_steps_trg before delete on public.bids for each row execute function public.car_files_keep_steps();

-- the cars already won get their file
select public.car_file_make(b.id) from public.bids b where b.status = 'won' and not exists (select 1 from public.car_files f where f.bid_id = b.id);

-- check: every column should say true
select to_regclass('public.car_files') is not null as files_table,
       not exists (select 1 from public.bids b where b.status = 'won' and not exists (select 1 from public.car_files f where f.bid_id = b.id)) as won_cars_have_files,
       not has_table_privilege('anon', 'public.car_files', 'select') as closed_to_visitors,
       not has_function_privilege('authenticated', 'public.car_file_make(uuid)', 'execute') as helper_locked;
