-- 99: one dealer, many companies.
-- A dealer is one name. A dealer can have several AP companies, each with its own registration number,
-- address, attention-to, email and phone. The car file picks the dealer from this list, and the invoice
-- picks the company it is made out to. A dealer with no login yet is fine: they can be invited later.

-- ── 1. the tables (staff read them, only the functions below write them) ──
create table if not exists public.dealers (
  id uuid primary key default gen_random_uuid(),
  name text not null check (btrim(name) <> ''),
  phone text, whatsapp text, email text, notes text,
  profile_id uuid unique references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists dealers_name_uq on public.dealers (lower(btrim(name)));

create table if not exists public.dealer_companies (
  id uuid primary key default gen_random_uuid(),
  dealer_id uuid not null references public.dealers(id) on delete cascade,
  name text not null check (btrim(name) <> ''),
  reg_no text, address text, attn text, email text, phone text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists dealer_companies_name_uq on public.dealer_companies (dealer_id, lower(btrim(name)));

alter table public.dealers enable row level security;
alter table public.dealer_companies enable row level security;
drop policy if exists dealers_read on public.dealers;
create policy dealers_read on public.dealers for select to authenticated using (public.is_japan_desk());
drop policy if exists dealer_companies_read on public.dealer_companies;
create policy dealer_companies_read on public.dealer_companies for select to authenticated using (public.is_japan_desk());
revoke all on public.dealers, public.dealer_companies from anon;
revoke insert, update, delete on public.dealers, public.dealer_companies from authenticated;

alter table public.car_files add column if not exists dealer_id uuid references public.dealers(id) on delete set null;
alter table public.money_orders add column if not exists company_id uuid references public.dealer_companies(id) on delete set null;

-- ── 2. every dealer with a login is in the list ──
create or replace function public.dealer_name_free(p_name text, p_email text) returns text
language plpgsql stable as $$
declare nm text := btrim(p_name);
begin
  if exists (select 1 from public.dealers where lower(btrim(name)) = lower(nm)) then nm := nm || ' (' || coalesce(p_email, 'account') || ')'; end if;
  return nm;
end $$;

insert into public.dealers (name, phone, whatsapp, email, profile_id)
select public.dealer_name_free(coalesce(nullif(btrim(p.company_name), ''), nullif(btrim(p.contact_name), ''), p.email), p.email),
       nullif(btrim(p.phone), ''), nullif(btrim(p.whatsapp), ''), p.email, p.id
  from public.profiles p
 where p.role = 'ap_holder' and not exists (select 1 from public.dealers d where d.profile_id = p.id)
 order by p.created_at;

create or replace function public.dealers_from_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'ap_holder' and not exists (select 1 from public.dealers where profile_id = new.id) then
    insert into public.dealers (name, phone, whatsapp, email, profile_id)
    values (public.dealer_name_free(coalesce(nullif(btrim(new.company_name), ''), nullif(btrim(new.contact_name), ''), new.email, 'Dealer'), new.email),
            nullif(btrim(new.phone), ''), nullif(btrim(new.whatsapp), ''), new.email, new.id);
  end if;
  return new;
end $$;
drop trigger if exists profiles_dealer_trg on public.profiles;
create trigger profiles_dealer_trg after insert or update of role on public.profiles for each row execute function public.dealers_from_profile();

update public.car_files f set dealer_id = d.id from public.dealers d where d.profile_id = f.ap_id and f.dealer_id is null;

-- picking a dealer fills the name, the phone and (for a hand-typed file) the dealer's login
create or replace function public.car_files_dealer() returns trigger
language plpgsql security definer set search_path = public as $$
declare d public.dealers;
begin
  if new.dealer_id is null or (tg_op = 'UPDATE' and new.dealer_id is not distinct from old.dealer_id) then return new; end if;
  select * into d from public.dealers where id = new.dealer_id;
  if d.id is null then return new; end if;
  new.party_name := d.name;
  new.party_phone := coalesce(nullif(btrim(d.phone), ''), nullif(btrim(d.whatsapp), ''), new.party_phone);
  if new.bid_id is null then new.ap_id := d.profile_id; end if;
  return new;
end $$;
drop trigger if exists car_files_dealer_trg on public.car_files;
create trigger car_files_dealer_trg before insert or update of dealer_id on public.car_files for each row execute function public.car_files_dealer();

-- ── 3. staff add and change dealers and their companies ──
create or replace function public.dealer_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare did uuid; nm text := btrim(coalesce(p ->> 'name', ''));
  t text := nullif(btrim(coalesce(p ->> 'phone', '')), '');
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  if nm = '' then raise exception 'Type the dealer name'; end if;
  if p ? 'id' and nullif(p ->> 'id', '') is not null then
    did := (p ->> 'id')::uuid;
    if exists (select 1 from public.dealers where id <> did and lower(btrim(name)) = lower(nm)) then raise exception 'There is already a dealer called %', nm; end if;
    update public.dealers set name = nm, phone = t, whatsapp = nullif(btrim(coalesce(p ->> 'whatsapp', '')), ''),
      email = nullif(btrim(coalesce(p ->> 'email', '')), ''), notes = nullif(btrim(coalesce(p ->> 'notes', '')), '') where id = did;
    if not found then raise exception 'Dealer not found'; end if;
    -- the car files that picked this dealer follow a new name
    update public.car_files set party_name = nm where dealer_id = did and party_name is distinct from nm;
  else
    if exists (select 1 from public.dealers where lower(btrim(name)) = lower(nm)) then raise exception 'There is already a dealer called %', nm; end if;
    insert into public.dealers (name, phone, whatsapp, email, notes)
    values (nm, t, nullif(btrim(coalesce(p ->> 'whatsapp', '')), ''), nullif(btrim(coalesce(p ->> 'email', '')), ''), nullif(btrim(coalesce(p ->> 'notes', '')), ''))
    returning id into did;
  end if;
  return did;
end $$;

create or replace function public.dealer_company_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; did uuid; nm text := btrim(coalesce(p ->> 'name', ''));
  v_active boolean := coalesce((p ->> 'active')::boolean, true);
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  if nm = '' then raise exception 'Type the company name'; end if;
  if p ? 'id' and nullif(p ->> 'id', '') is not null then
    cid := (p ->> 'id')::uuid;
    select dealer_id into did from public.dealer_companies where id = cid;
    if did is null then raise exception 'Company not found'; end if;
    if exists (select 1 from public.dealer_companies where dealer_id = did and id <> cid and lower(btrim(name)) = lower(nm)) then raise exception 'This dealer already has a company called %', nm; end if;
    update public.dealer_companies set name = nm, reg_no = nullif(btrim(coalesce(p ->> 'reg_no', '')), ''), address = nullif(btrim(coalesce(p ->> 'address', '')), ''),
      attn = nullif(btrim(coalesce(p ->> 'attn', '')), ''), email = nullif(btrim(coalesce(p ->> 'email', '')), ''), phone = nullif(btrim(coalesce(p ->> 'phone', '')), ''), active = v_active
     where id = cid;
  else
    did := (p ->> 'dealer_id')::uuid;
    if not exists (select 1 from public.dealers where id = did) then raise exception 'Dealer not found'; end if;
    if exists (select 1 from public.dealer_companies where dealer_id = did and lower(btrim(name)) = lower(nm)) then raise exception 'This dealer already has a company called %', nm; end if;
    insert into public.dealer_companies (dealer_id, name, reg_no, address, attn, email, phone, active)
    values (did, nm, nullif(btrim(coalesce(p ->> 'reg_no', '')), ''), nullif(btrim(coalesce(p ->> 'address', '')), ''), nullif(btrim(coalesce(p ->> 'attn', '')), ''),
            nullif(btrim(coalesce(p ->> 'email', '')), ''), nullif(btrim(coalesce(p ->> 'phone', '')), ''), v_active)
    returning id into cid;
  end if;
  return cid;
end $$;

-- a dealer with no car file, no invoice and no login can be removed
create or replace function public.dealer_remove(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  if exists (select 1 from public.dealers where id = p_id and profile_id is not null) then raise exception 'This dealer has a login: suspend the account instead'; end if;
  if exists (select 1 from public.car_files where dealer_id = p_id) then raise exception 'Car files use this dealer: they cannot be removed'; end if;
  delete from public.dealers where id = p_id;
end $$;

create or replace function public.dealer_company_remove(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  if exists (select 1 from public.money_orders where company_id = p_id) then raise exception 'An invoice uses this company: hide it instead'; end if;
  delete from public.dealer_companies where id = p_id;
end $$;

-- the dealer list on the Japan screens (same shape as before, plus the dealer id and the login)
create or replace function public.jp_dealers() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'ap_id', d.profile_id, 'name', d.name,
      'phone', coalesce(nullif(btrim(d.phone), ''), nullif(btrim(d.whatsapp), '')),
      'sees_won_price', coalesce(t.sees_won_price, false), 'deposit_pct', m.deposit_pct, 'cif_jpy', c.cif_jpy, 'cif_confirmed_at', c.confirmed_at,
      'companies', (select count(*) from public.dealer_companies x where x.dealer_id = d.id and x.active)) order by lower(d.name))
    from public.dealers d left join public.profiles p on p.id = d.profile_id
      left join public.dealer_terms t on t.ap_id = d.profile_id left join public.dealer_money m on m.ap_id = d.profile_id left join public.dealer_cif c on c.ap_id = d.profile_id
    where d.profile_id is null or p.status = 'active'), '[]'::jsonb);
end $$;

-- ── 4. the invoice goes to one company ──
-- the dealer of an order: the one on its car file, else the one whose login placed it
create or replace function public.money_inv_dealer(p_order uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select c.dealer_id from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1),
                  (select d.id from public.dealers d where d.profile_id = o.ap_id))
    from public.money_orders o where o.id = p_order $$;

-- the company on the invoice: the one picked, else the only active one
create or replace function public.money_inv_company(p_order uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select dc.id from public.money_orders o join public.dealer_companies dc on dc.id = o.company_id and dc.active where o.id = p_order),
                  (select min(dc.id::text)::uuid from public.dealer_companies dc
                    where dc.dealer_id = public.money_inv_dealer(p_order) and dc.active
                      and (select count(*) from public.dealer_companies x where x.dealer_id = dc.dealer_id and x.active) = 1)) $$;

-- more than one company and none picked, and no invoice name typed on the car file
create or replace function public.money_inv_needs_pick(p_order uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.money_inv_company(p_order) is null
     and (select count(*) from public.dealer_companies x where x.dealer_id = public.money_inv_dealer(p_order) and x.active) > 1
     and not exists (select 1 from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id)
                      where o.id = p_order and nullif(btrim(c.invoice_name), '') is not null) $$;

-- as in 97, with the picked company (or the dealer's only one) before the login's own details
create or replace function public.money_inv_buyer(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; p public.profiles; co public.dealer_companies; inv_name text;
begin
  select * into o from public.money_orders where id = p_order;
  select * into p from public.profiles where id = o.ap_id;
  select * into co from public.dealer_companies where id = public.money_inv_company(p_order);
  select nullif(btrim(c.invoice_name), '') into inv_name from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1;
  if co.id is not null then
    return jsonb_build_object('company', coalesce(inv_name, co.name), 'address', coalesce(co.address, ''), 'reg_no', coalesce(co.reg_no, ''),
      'attn', coalesce(co.attn, ''), 'email', coalesce(co.email, ''), 'tel', coalesce(co.phone, o.party_phone, ''));
  end if;
  return jsonb_build_object('company', coalesce(inv_name, nullif(btrim(p.company_name), ''), o.party_name), 'address', coalesce(p.address, ''),
    'reg_no', coalesce(p.company_reg_no, ''), 'attn', coalesce(p.contact_name, ''), 'email', coalesce(p.email, ''),
    'tel', coalesce(nullif(btrim(p.phone), ''), p.whatsapp, o.party_phone, ''));
end $$;

-- what the invoice screen offers
create or replace function public.money_inv_companies(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare did uuid := public.money_inv_dealer(p_order);
begin
  perform public.money_need_staff();
  return jsonb_build_object('dealer', (select name from public.dealers where id = did), 'dealer_id', did,
    'chosen', (select company_id from public.money_orders where id = p_order),
    'used', public.money_inv_company(p_order),
    'needs_pick', public.money_inv_needs_pick(p_order),
    'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'reg_no', c.reg_no, 'address', c.address) order by lower(c.name))
                             from public.dealer_companies c where c.dealer_id = did and c.active), '[]'::jsonb));
end $$;

create or replace function public.money_inv_company_set(p_order uuid, p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; co public.dealer_companies;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has this invoice'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if o.invoiced_on is not null and not public.is_admin() then raise exception 'The invoice is issued: only an admin can change it'; end if;
  if p_company is not null then
    select * into co from public.dealer_companies where id = p_company;
    if co.id is null or not co.active or co.dealer_id is distinct from public.money_inv_dealer(p_order) then raise exception 'That company does not belong to this dealer'; end if;
  end if;
  update public.money_orders set company_id = p_company where id = o.id;
  if o.invoiced_on is not null then
    perform public.money_inv_freeze(o.id, false);
    perform public.money_log(o.id, 'Invoice company changed to ' || coalesce(co.name, 'the default'));
  else
    perform public.money_log(o.id, 'Invoice made out to ' || coalesce(co.name, 'the default'));
  end if;
end $$;

-- as in 93, but a dealer with several companies must have one picked before the invoice is issued
create or replace function public.money_invoice(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; pct numeric; c jsonb; no_ text;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' or o.status <> 'open' then raise exception 'Only an open dealer order can be invoiced'; end if;
  if o.invoiced_on is not null then raise exception 'The invoice is already issued'; end if;
  if public.money_inv_needs_pick(o.id) then raise exception 'Pick the company this invoice is made out to first'; end if;
  if (select coalesce(sum(amount), 0) from public.money_charges where order_id = o.id) <= 0 then raise exception 'Add the invoice lines first'; end if;
  select deposit_pct into pct from public.dealer_money where ap_id = o.ap_id;
  if o.ap_id is null then pct := o.dep_agreed; end if;
  if pct is null then raise exception 'Set this dealer''s deposit %% first'; end if;
  select * into s from public.money_settings where id;
  no_ := public.money_inv_number(public.money_today(), true);
  update public.money_orders set invoiced_on = public.money_today(), invoice_no = no_, dep_mode = 'percent', dep_value = pct,
    deposit_due = public.money_today() + s.dealer_dep_days, balance_due = coalesce(balance_due, eta - s.balance_before_eta) where id = o.id;
  perform public.money_inv_freeze(o.id, true);
  c := public.money_calc(o.id);
  perform public.money_log(o.id, 'Invoice ' || no_ || ' issued: ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || ', deposit ' || pct || '% due ' || to_char(public.money_today() + s.dealer_dep_days, 'DD Mon YYYY'));
  perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || no_ || ': ' || o.car,
    'Total ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || '. Deposit ' || public.money_fmt('JPY', (c ->> 'deposit')::numeric) || ' due ' || to_char(public.money_today() + s.dealer_dep_days, 'DD Mon YYYY') || '.');
end $$;

-- ── 5. who may call what ──
do $$
declare f text;
begin
  foreach f in array array['dealer_save(jsonb)', 'dealer_company_save(jsonb)', 'dealer_remove(uuid)', 'dealer_company_remove(uuid)', 'jp_dealers()',
                           'money_inv_companies(uuid)', 'money_inv_company_set(uuid,uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['dealer_name_free(text,text)', 'dealers_from_profile()', 'car_files_dealer()', 'money_inv_dealer(uuid)', 'money_inv_company(uuid)', 'money_inv_needs_pick(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select to_regclass('public.dealers') is not null and to_regclass('public.dealer_companies') is not null as new_tables,
       not has_table_privilege('authenticated', 'public.dealers', 'insert') and not has_table_privilege('anon', 'public.dealer_companies', 'select') as tables_closed,
       (select count(*) from public.dealers where profile_id is not null) = (select count(*) from public.profiles where role = 'ap_holder') as every_login_listed,
       not has_function_privilege('authenticated', 'public.money_inv_company(uuid)', 'execute') as helpers_locked,
       (select prosrc like '%money_inv_needs_pick%' from pg_proc where proname = 'money_invoice' and pronamespace = 'public'::regnamespace) as invoice_asks_company;
