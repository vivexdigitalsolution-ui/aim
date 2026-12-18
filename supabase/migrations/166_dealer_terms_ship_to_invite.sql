-- 166: one dealer, with or without a login.
--  1. Payment terms belong to the DEALER (dealers.id), not to the login. A dealer with no login can have terms, and keeps them when he gets a login.
--     The money page and the invoice read the dealer of the order (company, car file or login). Today's terms are copied across.
--  2. "Send documents and accessories to": several addresses per dealer (company, address, ATTN, phone, email, courier DHL or EMS, one default).
--  3. An invitation to a dealer with no login (the create-user function) links the new login to the dealer with the same email, instead of making a second dealer.
-- Run after 165. Safe to run twice.

-- ── 1. payment terms on the dealer ──
alter table public.dealer_pay_terms add column if not exists dealer_id uuid references public.dealers(id) on delete cascade;
update public.dealer_pay_terms t set dealer_id = d.id from public.dealers d where d.profile_id = t.ap_id and t.dealer_id is null;
alter table public.dealer_pay_terms alter column ap_id drop not null;      -- a dealer with no login has no ap_id yet
create unique index if not exists dealer_pay_terms_main_dealer on public.dealer_pay_terms (dealer_id) where is_main;
create unique index if not exists dealer_pay_terms_name_dealer on public.dealer_pay_terms (dealer_id, lower(btrim(name)));

-- a term saved the old way (by login) or the new way (by dealer) always carries both
create or replace function public.dealer_pay_terms_fill() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.dealer_id is null and new.ap_id is not null then new.dealer_id := (select id from public.dealers where profile_id = new.ap_id); end if;
  if new.ap_id is null and new.dealer_id is not null then new.ap_id := (select profile_id from public.dealers where id = new.dealer_id); end if;
  return new;
end $$;
drop trigger if exists dealer_pay_terms_fill_trg on public.dealer_pay_terms;
create trigger dealer_pay_terms_fill_trg before insert on public.dealer_pay_terms for each row execute function public.dealer_pay_terms_fill();

-- the dealer an order belongs to: the company it is made out to, else the car file's dealer, else the login's dealer
create or replace function public.money_order_dealer(o public.money_orders) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select c.dealer_id from public.dealer_companies c where c.id = o.company_id),
                  (select f.dealer_id from public.car_files f where f.id = o.file_id),
                  (select d.id from public.dealers d where d.profile_id = o.ap_id))
$$;

create or replace function public.dealer_term_set(p_dealer uuid, p_id uuid, p_name text, p_pct numeric, p_dep_days int, p_bal_days int, p_main boolean)
returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; make_main boolean; has_main boolean; d public.dealers;
begin
  perform public.money_need_staff();
  select * into d from public.dealers where id = p_dealer;
  if d.id is null then raise exception 'Dealer not found'; end if;
  if btrim(coalesce(p_name, '')) = '' then raise exception 'Give the term a name'; end if;
  if p_pct is null or p_pct < 1 or p_pct > 100 then raise exception 'The deposit is between 1%% and 100%% (100%% is pay in full)'; end if;
  if p_dep_days is null or p_dep_days < 0 or p_dep_days > 90 or p_bal_days is null or p_bal_days < 0 or p_bal_days > 90 then raise exception 'Days are between 0 and 90'; end if;
  select exists (select 1 from public.dealer_pay_terms where dealer_id = p_dealer and is_main and id is distinct from p_id) into has_main;
  make_main := coalesce(p_main, false) or not has_main;      -- the first term of a dealer is the main one
  if make_main then update public.dealer_pay_terms set is_main = false where dealer_id = p_dealer and is_main and id is distinct from p_id; end if;
  if p_id is null then
    insert into public.dealer_pay_terms (ap_id, dealer_id, name, deposit_pct, deposit_days, balance_days, is_main, updated_name)
    values (d.profile_id, p_dealer, btrim(p_name), p_pct, p_dep_days, p_bal_days, make_main, public.money_who()) returning id into v;
  else
    update public.dealer_pay_terms set name = btrim(p_name), deposit_pct = p_pct, deposit_days = p_dep_days, balance_days = p_bal_days,
           is_main = (is_main or make_main), updated_at = now(), updated_name = public.money_who()
     where id = p_id and dealer_id = p_dealer returning id into v;
    if v is null then raise exception 'Term not found'; end if;
  end if;
  -- a dealer with a login: the main term's deposit is the deposit that the rest of the system reads
  if d.profile_id is not null and exists (select 1 from public.dealer_pay_terms where id = v and is_main) then
    insert into public.dealer_money (ap_id, deposit_pct, updated_name) values (d.profile_id, p_pct, public.money_who())
      on conflict (ap_id) do update set deposit_pct = excluded.deposit_pct, updated_at = now(), updated_name = excluded.updated_name;
  end if;
  return v;
end $$;

-- the old call (by login) is the new one
create or replace function public.dealer_term_save(p_ap uuid, p_id uuid, p_name text, p_pct numeric, p_dep_days int, p_bal_days int, p_main boolean)
returns uuid
language plpgsql security definer set search_path = public as $$
declare did uuid;
begin
  select id into did from public.dealers where profile_id = p_ap;
  if did is null then raise exception 'Not a dealer'; end if;
  return public.dealer_term_set(did, p_id, p_name, p_pct, p_dep_days, p_bal_days, p_main);
end $$;

-- the invoice: the order's dealer decides the term (same as the live function otherwise)
create or replace function public.money_invoice(p_id uuid, p_term uuid, p_date date, p_pct numeric, p_deposit_due date, p_balance_due date) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; t public.dealer_pay_terms; pct numeric; c jsonb; no_ text;
        today date := public.money_today(); inv_day date; dep_due date; bal_due date; dlr uuid;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' or o.status <> 'open' then raise exception 'Only an open dealer order can be invoiced'; end if;
  if o.invoiced_on is not null then raise exception 'The invoice is already issued'; end if;
  if public.money_inv_needs_pick(o.id) then raise exception 'Pick the company this invoice is made out to first'; end if;
  if (select coalesce(sum(amount), 0) from public.money_charges where order_id = o.id) <= 0 then raise exception 'Add the invoice lines first'; end if;
  select * into s from public.money_settings where id;

  inv_day := coalesce(p_date, today);
  if inv_day > today then raise exception 'The invoice date cannot be in the future'; end if;
  if inv_day < today - 400 then raise exception 'The invoice date is too far back'; end if;

  dlr := public.money_order_dealer(o);
  if p_term is not null then
    select * into t from public.dealer_pay_terms where id = p_term and dealer_id = dlr;
    if t.id is null then raise exception 'That term does not belong to this dealer'; end if;
  elsif o.ap_id is not null or o.dep_agreed is null then
    select * into t from public.dealer_pay_terms where dealer_id = dlr and is_main;      -- no term chosen: the main one (a dealer with no login and a deposit agreed on the car file keeps that deposit)
  end if;
  if o.ap_id is not null then
    pct := coalesce(p_pct, t.deposit_pct, (select deposit_pct from public.dealer_money where ap_id = o.ap_id));
  else
    pct := coalesce(p_pct, t.deposit_pct, o.dep_agreed);      -- no account: the term, else the deposit agreed on the car file
  end if;
  if pct is null then raise exception 'Set this dealer''s deposit %% first'; end if;
  if pct < 1 or pct > 100 then raise exception 'The deposit is between 1%% and 100%%'; end if;

  dep_due := coalesce(p_deposit_due, inv_day + coalesce(t.deposit_days, s.dealer_dep_days));
  if dep_due < inv_day then raise exception 'The deposit cannot be due before the invoice date'; end if;
  bal_due := coalesce(p_balance_due, o.balance_due, o.eta - coalesce(t.balance_days, s.balance_before_eta));
  if pct >= 100 then bal_due := dep_due; end if;      -- pay in full: one payment

  no_ := public.money_inv_number(inv_day, true);
  update public.money_orders set invoiced_on = inv_day, invoice_no = no_, dep_mode = 'percent', dep_value = pct,
    deposit_due = dep_due, balance_due = bal_due, inv_term = case when p_pct is not null and p_pct is distinct from t.deposit_pct then (case when pct >= 100 then '100% one-time payment' else pct || '% deposit, ' || (100 - pct) || '% balance' end) else coalesce(t.name, 'Custom') end
  where id = o.id;
  perform public.money_inv_freeze(o.id, true);
  c := public.money_calc(o.id);
  perform public.money_log(o.id, 'Invoice ' || no_ || ' issued' || case when inv_day < today then ' (dated ' || to_char(inv_day, 'DD Mon YYYY') || ')' else '' end
    || ': ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || ', ' || case when pct >= 100 then 'pay in full' else 'deposit ' || pct || '%' end || ' due ' || to_char(dep_due, 'DD Mon YYYY'));
  perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || no_ || ': ' || o.car,
    'Total ' || public.money_fmt('JPY', (c ->> 'total')::numeric) || '. ' || case when pct >= 100 then 'Payment' else 'Deposit' end || ' ' || public.money_fmt('JPY', (c ->> 'deposit')::numeric) || ' due ' || to_char(dep_due, 'DD Mon YYYY') || '.');
end $$;

-- the order page and the invoice form need the dealer of the order (money_get from file 165, plus dealer_id in 'order')
create or replace function public.money_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; s jsonb; car_ jsonb;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id;
  if o.id is null then raise exception 'Order not found'; end if;
  select data into s from public.invoice_setup where id;
  if o.kind = 'dealer' then car_ := public.money_inv_car(o.id); end if;
  return jsonb_build_object('order', (to_jsonb(o) - 'inv_frozen') || jsonb_build_object('dealer_id', public.money_order_dealer(o)), 'calc', public.money_calc(o.id), 'today', public.money_today(),
    'settings', (select to_jsonb(s2) - 'id' from public.money_settings s2 where id),
    'charges', coalesce((select jsonb_agg(jsonb_build_object('label', label, 'amount', amount) order by sort, id) from public.money_charges where order_id = o.id), '[]'),
    'payments', coalesce((select jsonb_agg(to_jsonb(p) order by p.paid_on desc, p.created_at desc) from public.money_payments p where p.order_id = o.id), '[]'),
    'docs', coalesce((select jsonb_agg(to_jsonb(d) order by d.created_at) from public.money_docs d where d.order_id = o.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('detail', detail, 'by', by_name, 'at', at) order by id desc) from public.money_events where order_id = o.id), '[]'),
    'deposit_pct', case when o.ap_id is null then o.dep_agreed else (select deposit_pct from public.dealer_money where ap_id = o.ap_id) end,
    'rating', case when o.kind = 'dealer' and o.ap_id is not null then public.money_rating(o.ap_id) end,
    'dealer_status', (select status from public.profiles where id = o.ap_id),
    'invoice', case when o.kind = 'dealer' then jsonb_build_object('car', car_,
      'buyer', public.money_inv_buyer(o.id),
      'loading_ports', coalesce((select jsonb_agg(x order by o2) from (
          select x, min(o2) o2 from (
            select btrim(v.t) x, v.n o2 from jsonb_array_elements_text(coalesce(s -> 'loading_ports', '[]'::jsonb)) with ordinality v(t, n)
            union all
            select name, 1000 + row_number() over (order by name) from public.jp_lists where kind = 'port' and active
          ) q where coalesce(x, '') <> '' group by x) q2), '[]'::jsonb),
      'discharge_ports', s -> 'discharge_ports',
      'company_ok', coalesce(s ->> 'company_name', '') <> '' and coalesce(s ->> 'bank_account', '') <> '',
      'next_no', case when o.invoice_no is null then public.money_inv_number(coalesce(o.invoiced_on, public.money_today()), false) end,
      'same_chassis', coalesce((select jsonb_agg(x.no || ' ' || x.party_name order by x.no) from public.money_orders x
          where x.id <> o.id and x.kind = 'dealer' and x.status in ('open', 'completed') and coalesce(car_ ->> 'chassis', '') <> ''
            and upper(coalesce(x.inv ->> 'chassis', (select l.chassis_no from public.lots l where l.id = x.lot_id), '')) = car_ ->> 'chassis'), '[]')) end);
end $$;

-- ── 2. where the original documents and accessories are sent ──
create table if not exists public.dealer_ship_to (
  id uuid primary key default gen_random_uuid(),
  dealer_id uuid not null references public.dealers(id) on delete cascade,
  company text not null check (btrim(company) <> ''),
  address text, attn text, phone text, email text,
  courier text not null default 'DHL' check (courier in ('DHL', 'EMS')),
  is_default boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists dealer_ship_to_default_one on public.dealer_ship_to (dealer_id) where is_default;
alter table public.dealer_ship_to enable row level security;
drop policy if exists dealer_ship_to_read on public.dealer_ship_to;
create policy dealer_ship_to_read on public.dealer_ship_to for select to authenticated using (public.is_japan_desk());
revoke all on public.dealer_ship_to from anon;
revoke insert, update, delete on public.dealer_ship_to from authenticated;

create or replace function public.dealer_ship_to_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid; did uuid := nullif(p ->> 'dealer_id', '')::uuid; co text := btrim(coalesce(p ->> 'company', ''));
  cr text := upper(btrim(coalesce(p ->> 'courier', 'DHL'))); mk boolean := coalesce((p ->> 'is_default')::boolean, false);
  act boolean := coalesce((p ->> 'active')::boolean, true);
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  if co = '' then raise exception 'Type the company name'; end if;
  if cr not in ('DHL', 'EMS') then raise exception 'The courier is DHL or EMS'; end if;
  if nullif(p ->> 'id', '') is not null then
    sid := (p ->> 'id')::uuid;
    select dealer_id into did from public.dealer_ship_to where id = sid;
    if did is null then raise exception 'Address not found'; end if;
  elsif did is null or not exists (select 1 from public.dealers where id = did) then raise exception 'Dealer not found';
  end if;
  -- the first address of a dealer is the default one
  if not exists (select 1 from public.dealer_ship_to where dealer_id = did and is_default and id is distinct from sid) then mk := true; end if;
  if mk then update public.dealer_ship_to set is_default = false where dealer_id = did and is_default and id is distinct from sid; end if;
  if sid is null then
    insert into public.dealer_ship_to (dealer_id, company, address, attn, phone, email, courier, is_default, active)
    values (did, co, nullif(btrim(coalesce(p ->> 'address', '')), ''), nullif(btrim(coalesce(p ->> 'attn', '')), ''), nullif(btrim(coalesce(p ->> 'phone', '')), ''),
            nullif(btrim(coalesce(p ->> 'email', '')), ''), cr, mk, act) returning id into sid;
  else
    update public.dealer_ship_to set company = co, address = nullif(btrim(coalesce(p ->> 'address', '')), ''), attn = nullif(btrim(coalesce(p ->> 'attn', '')), ''),
           phone = nullif(btrim(coalesce(p ->> 'phone', '')), ''), email = nullif(btrim(coalesce(p ->> 'email', '')), ''), courier = cr, is_default = mk, active = act
     where id = sid;
  end if;
  return sid;
end $$;

create or replace function public.dealer_ship_to_remove(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare did uuid; was boolean;
begin
  if not public.is_staff() then raise exception 'Only the sales staff change dealers' using errcode = '42501'; end if;
  select dealer_id, is_default into did, was from public.dealer_ship_to where id = p_id;
  if did is null then raise exception 'Address not found'; end if;
  delete from public.dealer_ship_to where id = p_id;
  if was then update public.dealer_ship_to set is_default = true where id = (select id from public.dealer_ship_to where dealer_id = did order by created_at limit 1); end if;
end $$;

-- ── 3. an invitation to a dealer with no login joins that dealer ──
create or replace function public.dealers_from_profile() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int; did uuid;
begin
  if new.role = 'ap_holder' and not exists (select 1 from public.dealers where profile_id = new.id) then
    -- the dealer the staff typed with this same email and no login yet: the new login becomes his login
    select count(*), (array_agg(id))[1] into n, did from public.dealers
     where profile_id is null and nullif(btrim(email), '') is not null and lower(btrim(email)) = lower(btrim(new.email));
    if n = 1 then
      update public.dealers set profile_id = new.id where id = did;
      update public.dealer_pay_terms set ap_id = new.id where dealer_id = did and ap_id is null;
      insert into public.dealer_money (ap_id, deposit_pct, updated_name)
        select new.id, deposit_pct, 'invitation' from public.dealer_pay_terms where dealer_id = did and is_main
        on conflict (ap_id) do nothing;
    else
      insert into public.dealers (name, phone, whatsapp, email, profile_id)
      values (public.dealer_name_free(coalesce(nullif(btrim(new.company_name), ''), nullif(btrim(new.contact_name), ''), new.email, 'Dealer'), new.email),
              nullif(btrim(new.phone), ''), nullif(btrim(new.whatsapp), ''), new.email, new.id);
    end if;
  end if;
  return new;
end $$;

-- ── who may call what ──
do $$ declare f text;
begin
  foreach f in array array['dealer_term_set(uuid,uuid,text,numeric,int,int,boolean)', 'dealer_term_save(uuid,uuid,text,numeric,int,int,boolean)', 'money_invoice(uuid,uuid,date,numeric,date,date)',
                           'money_get(uuid)', 'dealer_ship_to_save(jsonb)', 'dealer_ship_to_remove(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  revoke all on function public.money_order_dealer(public.money_orders) from public, anon;
  grant execute on function public.money_order_dealer(public.money_orders) to authenticated;
end $$;
notify pgrst, 'reload schema';

-- check: every term has its dealer (orphans 0); the second number is the dealers with no login
select (select count(*) from public.dealer_pay_terms where dealer_id is null) as terms_without_dealer,
       (select count(*) from public.dealers where profile_id is null) as dealers_without_login,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'money_get') as money_get_versions;
