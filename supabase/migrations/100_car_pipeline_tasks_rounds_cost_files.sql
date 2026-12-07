-- 100: the car file pipeline.
--  1. our own steps (invoice sent, shipment booked, documents ready) and the ticked tasks of every step
--  2. rounds: a car that comes back to Japan starts a new round; the old one stays in the history
--  3. the invoice and the transfer receipt of every cost (the files themselves live in Cloudflare R2)

-- ── 1. rounds, and PAW-J stock that was sold ──
alter table public.car_files add column if not exists round int not null default 1;
alter table public.car_files add column if not exists round_start text;
alter table public.car_files add column if not exists was_stock boolean not null default false;
update public.car_files set was_stock = true where source = 'stock' and not was_stock;
create or replace function public.car_files_was_stock() returns trigger
language plpgsql as $$
begin
  if new.source = 'stock' then new.was_stock := true; end if;
  return new;
end $$;
drop trigger if exists car_files_was_stock_trg on public.car_files;
create trigger car_files_was_stock_trg before insert or update of source on public.car_files for each row execute function public.car_files_was_stock();

-- every step recorded for the dealer belongs to the round the car was in
alter table public.order_updates add column if not exists round int not null default 1;
create or replace function public.order_updates_round() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.file_id is not null then new.round := coalesce((select round from public.car_files where id = new.file_id), 1); end if;
  return new;
end $$;
drop trigger if exists order_updates_round_trg on public.order_updates;
create trigger order_updates_round_trg before insert on public.order_updates for each row execute function public.order_updates_round();

-- ── 2. our own steps ──
create table if not exists public.car_progress (
  file_id uuid not null references public.car_files(id) on delete cascade,
  round int not null default 1,
  step text not null check (step in ('invoice', 'shipment', 'documents')),
  done_at timestamptz not null default now(),
  done_by uuid,
  primary key (file_id, round, step)
);
create table if not exists public.car_task_ticks (
  file_id uuid not null references public.car_files(id) on delete cascade,
  round int not null default 1,
  task text not null check (task ~ '^[a-z_]+\.[a-z_]+$'),
  done_at timestamptz not null default now(),
  done_by uuid,
  primary key (file_id, round, task)
);
do $$
declare t text;
begin
  foreach t in array array['car_progress', 'car_task_ticks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_desk', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.is_japan_desk()) with check (public.is_japan_desk())', t || '_desk', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- the invoice step follows the invoice, the shipment step follows the booking
create or replace function public.car_progress_from_invoice() returns trigger
language plpgsql security definer set search_path = public as $$
declare f uuid; r int;
begin
  if new.invoiced_on is null then return new; end if;
  select c.id, c.round into f, r from public.car_files c where c.id = new.file_id or (new.bid_id is not null and c.bid_id = new.bid_id) limit 1;
  if f is not null then insert into public.car_progress (file_id, round, step) values (f, r, 'invoice') on conflict do nothing; end if;
  return new;
end $$;
drop trigger if exists money_orders_progress_trg on public.money_orders;
create trigger money_orders_progress_trg after insert or update of invoiced_on on public.money_orders for each row execute function public.car_progress_from_invoice();

create or replace function public.car_progress_from_shipment() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if nullif(btrim(coalesce(new.vessel, '')), '') is not null and new.etd is not null then
    insert into public.car_progress (file_id, round, step) select new.file_id, c.round, 'shipment' from public.car_files c where c.id = new.file_id on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists car_shipments_progress_trg on public.car_shipments;
create trigger car_shipments_progress_trg after insert or update on public.car_shipments for each row execute function public.car_progress_from_shipment();

insert into public.car_progress (file_id, round, step)
select c.id, c.round, 'invoice' from public.car_files c join public.money_orders m on (m.file_id = c.id or (m.bid_id is not null and m.bid_id = c.bid_id)) and m.invoiced_on is not null on conflict do nothing;
insert into public.car_progress (file_id, round, step)
select s.file_id, c.round, 'shipment' from public.car_shipments s join public.car_files c on c.id = s.file_id where nullif(btrim(coalesce(s.vessel, '')), '') is not null and s.etd is not null on conflict do nothing;

-- ── 3. a car that comes back ──
create table if not exists public.car_problems (
  id uuid primary key default gen_random_uuid(),
  file_id uuid not null references public.car_files(id) on delete cascade,
  round int not null,
  reason text not null check (reason in ('no_payment', 'car_issue', 'cancelled', 'other')),
  outcome text not null check (outcome in ('same', 'other', 'auction', 'close')),
  note text,
  deposit_action text not null default 'none' check (deposit_action in ('none', 'refund', 'refund_partly', 'keep')),
  deposit_refund_jpy numeric check (deposit_refund_jpy is null or deposit_refund_jpy >= 0),
  created_at timestamptz not null default now(),
  created_by uuid
);
alter table public.car_problems enable row level security;
drop policy if exists car_problems_read on public.car_problems;
create policy car_problems_read on public.car_problems for select to authenticated using (public.is_japan_desk());
revoke all on public.car_problems from anon;
revoke insert, update, delete on public.car_problems from authenticated;
grant select on public.car_problems to authenticated;

create or replace function public.jp_problem(p_file uuid, p_reason text, p_outcome text, p_note text default null, p_deposit text default 'none', p_refund numeric default null) returns int
language plpgsql security definer set search_path = public as $$
declare f public.car_files; o record; nr int;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file for update;
  if f.id is null then raise exception 'File not found'; end if;
  if f.result <> 'won' then raise exception 'Only a won car can come back'; end if;
  if f.closed_at is not null then raise exception 'Reopen the case first'; end if;
  if f.bid_id is not null and p_outcome in ('other', 'auction') then raise exception 'This car came from a bid: ship it again to the same dealer, or close the case'; end if;
  if p_deposit = 'refund_partly' and (p_refund is null or p_refund < 0) then raise exception 'Enter the amount to refund'; end if;
  insert into public.car_problems (file_id, round, reason, outcome, note, deposit_action, deposit_refund_jpy, created_by)
  values (f.id, f.round, p_reason, p_outcome, nullif(btrim(coalesce(p_note, '')), ''), p_deposit, case when p_deposit = 'refund_partly' then p_refund end, auth.uid());
  select m.id, m.no into o from public.money_orders m where m.file_id = f.id or (f.bid_id is not null and m.bid_id = f.bid_id) order by m.created_at desc limit 1;
  if o.id is not null then
    perform public.money_log(o.id, 'Car problem (' || p_reason || '), next: ' || p_outcome || '. Deposit: ' || p_deposit || case when p_deposit = 'refund_partly' then ' (refund ¥' || p_refund || ')' else '' end);
  end if;
  nr := f.round + 1;
  if p_outcome = 'close' then
    update public.car_files set closed_at = now() where id = f.id;
    return f.round;
  elsif p_outcome = 'same' then
    update public.car_files set round = nr, round_start = 'shipment' where id = f.id;
  else
    -- another buyer, or back to auction: the old buyer's invoice keeps its record but is no longer this car's
    update public.money_orders set file_id = null where file_id = f.id;
    update public.car_files set round = nr, round_start = case when p_outcome = 'other' then 'sold' else 'bidding' end,
      source = 'stock', was_stock = true, dealer_id = null, ap_id = null, party_name = 'PAW-J stock', party_phone = null, offer_jpy = null, deposit_jpy = null,
      cif_charge_jpy = null, body_markup_jpy = null, giveback_jpy = 0, inland_charge_jpy = null,
      result = case when p_outcome = 'auction' then 'bidding' else result end,
      won_price_jpy = case when p_outcome = 'auction' then null else won_price_jpy end
     where id = f.id;
  end if;
  return nr;
end $$;

-- ── 4. the invoice and the receipt of a cost ──
create table if not exists public.cost_files (
  id uuid primary key default gen_random_uuid(),
  cost_id uuid not null references public.order_costs(id) on delete cascade,
  kind text not null check (kind in ('invoice', 'receipt')),
  name text not null,
  path text not null unique,
  size_bytes bigint,
  created_at timestamptz not null default now(),
  created_by uuid
);
create index if not exists cost_files_cost_idx on public.cost_files (cost_id);
alter table public.cost_files enable row level security;
drop policy if exists cost_files_read on public.cost_files;
create policy cost_files_read on public.cost_files for select to authenticated using (public.is_japan_desk());
revoke all on public.cost_files from anon;
revoke insert, update, delete on public.cost_files from authenticated;
grant select on public.cost_files to authenticated;

-- the file store asks this with the browser's own sign-in: may this person put or read a file at this path?
create or replace function public.cost_file_auth(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_japan_desk() and p_path ~ '^costs/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,120}$'
     and exists (select 1 from public.order_costs c where c.id = split_part(p_path, '/', 2)::uuid) $$;

create or replace function public.cost_file_add(p_cost uuid, p_kind text, p_name text, p_path text, p_size bigint) returns uuid
language plpgsql security definer set search_path = public as $$
declare nid uuid;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  if not public.cost_file_auth(p_path) or split_part(p_path, '/', 2) <> p_cost::text then raise exception 'That file does not belong to this cost'; end if;
  insert into public.cost_files (cost_id, kind, name, path, size_bytes, created_by) values (p_cost, p_kind, left(btrim(p_name), 160), p_path, p_size, auth.uid()) returning id into nid;
  return nid;
end $$;

create or replace function public.cost_file_remove(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare p text;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  delete from public.cost_files where id = p_id returning path into p;
  return p;
end $$;

do $$
declare f text;
begin
  foreach f in array array['jp_problem(uuid,text,text,text,text,numeric)', 'cost_file_auth(text)', 'cost_file_add(uuid,text,text,text,bigint)', 'cost_file_remove(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['car_files_was_stock()', 'order_updates_round()', 'car_progress_from_invoice()', 'car_progress_from_shipment()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select exists (select 1 from information_schema.columns where table_name = 'car_files' and column_name = 'round')
   and to_regclass('public.car_progress') is not null and to_regclass('public.car_task_ticks') is not null as steps_ready,
       to_regclass('public.car_problems') is not null and to_regclass('public.cost_files') is not null as problems_and_files,
       not has_table_privilege('authenticated', 'public.cost_files', 'insert') and not has_table_privilege('anon', 'public.car_progress', 'select') as closed_to_others,
       not has_function_privilege('authenticated', 'public.car_progress_from_invoice()', 'execute') as helpers_locked,
       (select count(*) from public.car_progress where step = 'invoice') as invoices_marked,
       (select count(*) from public.car_files where was_stock) as stock_cars;
