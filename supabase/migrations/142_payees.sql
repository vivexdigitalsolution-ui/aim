-- 142: PAYABLES step 1: who we pay (payees), their venues, bank accounts and payment terms.
-- A payee is an auction house (USS, TAA), a platform (ASNET, invoiced by Autoserver), a shipping line, an insurer, an inland carrier, or anything else we pay.
-- Terms: days after the sale, days after the invoice date, end of the month, prepaid, or "use the date printed on the invoice". Blank = not set yet (Alex fills later).
-- Bank accounts are per payee and PURPOSE (USS Nagoya has one account for the car statement and another for relisting fees); a venue may have its own.
-- Staff only, through functions. Run after 141. Safe to run twice.
create table if not exists public.pay_payees (
  id uuid primary key default gen_random_uuid(),
  name text not null check (btrim(name) <> ''),
  kind text not null default 'other' check (kind in ('auction', 'platform', 'freight', 'insurance', 'transport', 'other')),
  invoiced_by text, member_no text,
  term_kind text check (term_kind in ('days_after_sale', 'days_after_invoice', 'end_of_month', 'prepaid', 'on_invoice')),
  term_days int check (term_days is null or term_days between 0 and 365),
  currency text not null default 'JPY', note text,
  active boolean not null default true, created_at timestamptz not null default now()
);
create unique index if not exists pay_payees_name_uq on public.pay_payees (lower(btrim(name)));
create table if not exists public.pay_venues (
  id uuid primary key default gen_random_uuid(),
  payee_id uuid not null references public.pay_payees(id) on delete cascade,
  name text not null check (btrim(name) <> ''), member_no text,
  term_kind text check (term_kind in ('days_after_sale', 'days_after_invoice', 'end_of_month', 'prepaid', 'on_invoice')), term_days int check (term_days is null or term_days between 0 and 365),
  active boolean not null default true
);
create unique index if not exists pay_venues_uq on public.pay_venues (payee_id, lower(btrim(name)));
create table if not exists public.pay_banks (
  id uuid primary key default gen_random_uuid(),
  payee_id uuid not null references public.pay_payees(id) on delete cascade,
  venue_id uuid references public.pay_venues(id) on delete cascade,
  purpose text not null default 'Invoices', bank_name text, branch text, account_type text, account_no text not null check (btrim(account_no) <> ''), account_name text,
  active boolean not null default true
);
create unique index if not exists pay_banks_uq on public.pay_banks (payee_id, coalesce(venue_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(purpose)), account_no);
alter table public.pay_payees enable row level security; alter table public.pay_venues enable row level security; alter table public.pay_banks enable row level security;
revoke all on public.pay_payees, public.pay_venues, public.pay_banks from anon, authenticated;

-- the screen
insert into public.role_access_default (role, screen, allowed) values ('manager','payables',true), ('staff','payables',false), ('accounts','payables',true), ('japan','payables',false) on conflict (role, screen) do nothing;
insert into public.role_access (role, screen, allowed) values ('manager','payables',true), ('staff','payables',false), ('accounts','payables',true), ('japan','payables',false) on conflict (role, screen) do nothing;

-- first payees, from the invoices and bank slips Alex sent (terms he gave: USS 7 days, TAA 5, ASNET 3; the rest he will set)
do $seed$
declare u uuid; t uuid; a uuid; e uuid; i uuid;
begin
  if exists (select 1 from public.pay_payees) then return; end if;
  insert into public.pay_payees (name, kind, member_no, term_kind, term_days) values ('USS', 'auction', 'Y5816', 'days_after_sale', 7) returning id into u;
  insert into public.pay_venues (payee_id, name, member_no) values (u, 'USS Nagoya', 'Y5816'), (u, 'USS Tokyo', 'Y5816'), (u, 'USS Yokohama', 'Y5816');
  insert into public.pay_banks (payee_id, purpose, bank_name, branch, account_type, account_no, account_name) values
    (u, 'Car statement', 'MUFG', '振込集中錦支店', 'Ordinary', '2026385', 'カ）ユーエスエス ナゴヤカイジョウ'),
    (u, 'Relisting fee', 'MUFG', 'うみかぜ支店', 'Ordinary', '7345633', 'カ）ユ-エスエスナゴヤカイジヨウ');
  insert into public.pay_payees (name, kind, member_no, invoiced_by, term_kind, term_days, note) values ('TAA (TC-web)', 'auction', 'TY3202', 'Sigma Networks', 'days_after_sale', 5, 'Statement covers several sale dates. Inland transfer fees are on the same statement.') returning id into t;
  insert into public.pay_banks (payee_id, purpose, bank_name, branch, account_type, account_no, account_name) values (t, 'Statement', 'MUFG', 'きよなみ支店', 'Current', '2772437', 'カ）シグマネットワークス');
  insert into public.pay_payees (name, kind, member_no, invoiced_by, term_kind, term_days) values ('ASNET', 'platform', '07215850', 'Autoserver', 'days_after_sale', 3) returning id into a;
  insert into public.pay_banks (payee_id, purpose, bank_name, branch, account_type, account_no, account_name) values (a, 'Invoices', 'MUFG', 'はつはる支店', 'Ordinary', '2482722', '(株)オートサーバー');
  insert into public.pay_payees (name, kind, term_kind, currency) values ('Eastern Car Liner', 'freight', 'prepaid', 'USD') returning id into e;
  insert into public.pay_banks (payee_id, purpose, bank_name, branch, account_type, account_no, account_name) values (e, 'Ocean freight', 'Mizuho', '銀座支店', 'Ordinary', '4097389', 'EASTERN CAR LINER,LTD.');
  insert into public.pay_payees (name, kind) values ('ECL Agency', 'insurance') returning id into i;
  insert into public.pay_banks (payee_id, purpose, bank_name, branch, account_type, account_no, account_name) values (i, 'Insurance', 'Mizuho', '銀座支店', 'Ordinary', '2821888', 'ECLエージェンシー株式会社');
end $seed$;

-- list everything for the page
create or replace function public.pay_payees_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind, 'invoiced_by', p.invoiced_by, 'member_no', p.member_no, 'term_kind', p.term_kind, 'term_days', p.term_days,
      'currency', p.currency, 'note', p.note, 'active', p.active,
      'venues', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'member_no', v.member_no, 'term_kind', v.term_kind, 'term_days', v.term_days, 'active', v.active) order by v.name) from public.pay_venues v where v.payee_id = p.id), '[]'::jsonb),
      'banks', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'venue_id', b.venue_id, 'purpose', b.purpose, 'bank_name', b.bank_name, 'branch', b.branch, 'account_type', b.account_type, 'account_no', b.account_no, 'account_name', b.account_name, 'active', b.active) order by b.purpose) from public.pay_banks b where b.payee_id = p.id), '[]'::jsonb))
    order by p.active desc, case p.kind when 'auction' then 1 when 'platform' then 2 when 'freight' then 3 when 'insurance' then 4 when 'transport' then 5 else 6 end, lower(p.name)) from public.pay_payees p), '[]'::jsonb);
end $$;

create or replace function public.pay_payee_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid; k text := coalesce(nullif(p ->> 'kind', ''), 'other'); tk text := nullif(p ->> 'term_kind', ''); td int := (nullif(p ->> 'term_days', ''))::int;
begin
  perform public.money_need_staff();
  if btrim(coalesce(p ->> 'name', '')) = '' then raise exception 'Enter the payee name'; end if;
  if tk in ('days_after_sale', 'days_after_invoice') and td is null then raise exception 'Enter how many days'; end if;
  if tk not in ('days_after_sale', 'days_after_invoice') then td := null; end if;
  if id_ is null then
    insert into public.pay_payees (name, kind, invoiced_by, member_no, term_kind, term_days, currency, note) values (btrim(p ->> 'name'), k, nullif(btrim(p ->> 'invoiced_by'), ''), nullif(btrim(p ->> 'member_no'), ''), tk, td, coalesce(nullif(p ->> 'currency', ''), 'JPY'), nullif(btrim(p ->> 'note'), '')) returning id into id_;
  else
    update public.pay_payees set name = btrim(p ->> 'name'), kind = k, invoiced_by = nullif(btrim(p ->> 'invoiced_by'), ''), member_no = nullif(btrim(p ->> 'member_no'), ''), term_kind = tk, term_days = td,
      currency = coalesce(nullif(p ->> 'currency', ''), 'JPY'), note = nullif(btrim(p ->> 'note'), ''), active = coalesce((p ->> 'active')::boolean, true) where id = id_;
  end if;
  return id_;
exception when unique_violation then raise exception 'A payee with this name already exists';
end $$;

create or replace function public.pay_venue_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid; tk text := nullif(p ->> 'term_kind', ''); td int := (nullif(p ->> 'term_days', ''))::int;
begin
  perform public.money_need_staff();
  if btrim(coalesce(p ->> 'name', '')) = '' then raise exception 'Enter the venue name'; end if;
  if tk not in ('days_after_sale', 'days_after_invoice') then td := null; end if;
  if id_ is null then
    insert into public.pay_venues (payee_id, name, member_no, term_kind, term_days) values ((p ->> 'payee_id')::uuid, btrim(p ->> 'name'), nullif(btrim(p ->> 'member_no'), ''), tk, td) returning id into id_;
  else
    update public.pay_venues set name = btrim(p ->> 'name'), member_no = nullif(btrim(p ->> 'member_no'), ''), term_kind = tk, term_days = td, active = coalesce((p ->> 'active')::boolean, true) where id = id_;
  end if;
  return id_;
exception when unique_violation then raise exception 'This payee already has a venue with this name';
end $$;

create or replace function public.pay_bank_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid;
begin
  perform public.money_need_staff();
  if btrim(coalesce(p ->> 'account_no', '')) = '' then raise exception 'Enter the account number'; end if;
  if id_ is null then
    insert into public.pay_banks (payee_id, venue_id, purpose, bank_name, branch, account_type, account_no, account_name) values ((p ->> 'payee_id')::uuid, (nullif(p ->> 'venue_id', ''))::uuid, coalesce(nullif(btrim(p ->> 'purpose'), ''), 'Invoices'),
      nullif(btrim(p ->> 'bank_name'), ''), nullif(btrim(p ->> 'branch'), ''), nullif(btrim(p ->> 'account_type'), ''), btrim(p ->> 'account_no'), nullif(btrim(p ->> 'account_name'), '')) returning id into id_;
  else
    update public.pay_banks set venue_id = (nullif(p ->> 'venue_id', ''))::uuid, purpose = coalesce(nullif(btrim(p ->> 'purpose'), ''), 'Invoices'), bank_name = nullif(btrim(p ->> 'bank_name'), ''), branch = nullif(btrim(p ->> 'branch'), ''),
      account_type = nullif(btrim(p ->> 'account_type'), ''), account_no = btrim(p ->> 'account_no'), account_name = nullif(btrim(p ->> 'account_name'), ''), active = coalesce((p ->> 'active')::boolean, true) where id = id_;
  end if;
  return id_;
exception when unique_violation then raise exception 'This account is already saved for this payee and purpose';
end $$;

revoke all on function public.pay_payees_list(), public.pay_payee_save(jsonb), public.pay_venue_save(jsonb), public.pay_bank_save(jsonb) from public, anon;
grant execute on function public.pay_payees_list(), public.pay_payee_save(jsonb), public.pay_venue_save(jsonb), public.pay_bank_save(jsonb) to authenticated;
notify pgrst, 'reload schema';
select (select count(*) from public.pay_payees) as payees, to_regprocedure('public.pay_payees_list()') is not null as ready;
