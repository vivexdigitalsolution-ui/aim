-- 122: payment terms for an AP holder (several, one of them the main one), and an invoice that is issued with a chosen term and chosen dates.
-- Before: one deposit % per dealer (dealer_money, 20 to 50), the days (7 and 7) the same for everyone, and the invoice date always today.
-- Now:  * an AP holder can have several terms: a name, the deposit % (100 = pay in full), the deposit due in days after the invoice,
--         and the balance due in days before the ETA. One is the MAIN term.
--       * the main term's deposit % is kept in dealer_money as before, so every screen that reads it keeps working.
--       * when an invoice is issued, staff start from the main term, may pick another term or change the numbers for this invoice only,
--         and may back-date the invoice date (a forgotten invoice). The due dates come from the term and can be edited.
-- Run after 121. Safe to run twice.

-- 1. the terms
create table if not exists public.dealer_pay_terms (
  id            uuid primary key default gen_random_uuid(),
  ap_id         uuid not null references public.profiles(id) on delete cascade,
  name          text not null check (length(btrim(name)) between 1 and 60),
  deposit_pct   numeric not null check (deposit_pct between 1 and 100),
  deposit_days  int not null default 7 check (deposit_days between 0 and 90),
  balance_days  int not null default 7 check (balance_days between 0 and 90),      -- before the ETA
  is_main       boolean not null default false,
  updated_at    timestamptz not null default now(),
  updated_name  text
);
create unique index if not exists dealer_pay_terms_main_one on public.dealer_pay_terms (ap_id) where is_main;
create unique index if not exists dealer_pay_terms_name_one on public.dealer_pay_terms (ap_id, lower(btrim(name)));
alter table public.dealer_pay_terms enable row level security;
drop policy if exists dealer_pay_terms_staff on public.dealer_pay_terms;
create policy dealer_pay_terms_staff on public.dealer_pay_terms for select to authenticated using (public.is_staff());
revoke all on public.dealer_pay_terms from anon, authenticated;
grant select on public.dealer_pay_terms to authenticated;

-- a pay-in-full term is 100%: the old deposit box allowed 20 to 50 only
do $$ declare c text;
begin
  for c in select conname from pg_constraint where conrelid = 'public.dealer_money'::regclass and contype = 'c' and pg_get_constraintdef(oid) ilike '%deposit_pct%' loop
    execute format('alter table public.dealer_money drop constraint %I', c);
  end loop;
  alter table public.dealer_money add constraint dealer_money_deposit_pct_check check (deposit_pct between 1 and 100);
end $$;

-- the term an invoice was issued with (for the record)
alter table public.money_orders add column if not exists inv_term text;

-- every dealer that has a deposit % today gets it as the main term, with today's company days
insert into public.dealer_pay_terms (ap_id, name, deposit_pct, deposit_days, balance_days, is_main, updated_name)
select m.ap_id, case when m.deposit_pct >= 100 then '100% one-time payment' else m.deposit_pct::text || '% deposit, ' || (100 - m.deposit_pct)::text || '% balance' end, m.deposit_pct, coalesce(s.dealer_dep_days, 7), coalesce(s.balance_before_eta, 7), true, 'migration 122'
from public.dealer_money m cross join (select * from public.money_settings where id) s
where not exists (select 1 from public.dealer_pay_terms t where t.ap_id = m.ap_id);

-- 2. add, change, set as main, delete (staff)
create or replace function public.dealer_term_save(p_ap uuid, p_id uuid, p_name text, p_pct numeric, p_dep_days int, p_bal_days int, p_main boolean)
returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; make_main boolean; has_main boolean;
begin
  perform public.money_need_staff();
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Not a dealer'; end if;
  if btrim(coalesce(p_name, '')) = '' then raise exception 'Give the term a name'; end if;
  if p_pct is null or p_pct < 1 or p_pct > 100 then raise exception 'The deposit is between 1%% and 100%% (100%% is pay in full)'; end if;
  if p_dep_days is null or p_dep_days < 0 or p_dep_days > 90 or p_bal_days is null or p_bal_days < 0 or p_bal_days > 90 then raise exception 'Days are between 0 and 90'; end if;
  select exists (select 1 from public.dealer_pay_terms where ap_id = p_ap and is_main and id is distinct from p_id) into has_main;
  make_main := coalesce(p_main, false) or not has_main;      -- the first term of a dealer is the main one
  if make_main then update public.dealer_pay_terms set is_main = false where ap_id = p_ap and is_main and id is distinct from p_id; end if;
  if p_id is null then
    insert into public.dealer_pay_terms (ap_id, name, deposit_pct, deposit_days, balance_days, is_main, updated_name)
    values (p_ap, btrim(p_name), p_pct, p_dep_days, p_bal_days, make_main, public.money_who()) returning id into v;
  else
    update public.dealer_pay_terms set name = btrim(p_name), deposit_pct = p_pct, deposit_days = p_dep_days, balance_days = p_bal_days,
           is_main = (is_main or make_main), updated_at = now(), updated_name = public.money_who()
     where id = p_id and ap_id = p_ap returning id into v;
    if v is null then raise exception 'Term not found'; end if;
  end if;
  -- the main term's deposit is the dealer's deposit that the rest of the system reads
  if exists (select 1 from public.dealer_pay_terms where id = v and is_main) then
    insert into public.dealer_money (ap_id, deposit_pct, updated_name) values (p_ap, p_pct, public.money_who())
      on conflict (ap_id) do update set deposit_pct = excluded.deposit_pct, updated_at = now(), updated_name = excluded.updated_name;
  end if;
  return v;
end $$;

create or replace function public.dealer_term_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t public.dealer_pay_terms;
begin
  perform public.money_need_staff();
  select * into t from public.dealer_pay_terms where id = p_id;
  if t.id is null then raise exception 'Term not found'; end if;
  if t.is_main then raise exception 'Make another term the main one first'; end if;
  delete from public.dealer_pay_terms where id = p_id;
end $$;

-- the old deposit box (Orders & money > Dealers) now changes the main term too
create or replace function public.dealer_deposit_set(p_ap uuid, p_pct numeric) returns void
language plpgsql security definer set search_path = public as $$
declare m public.dealer_pay_terms; s public.money_settings;
begin
  perform public.money_need_staff();
  if p_pct is null or p_pct < 20 or p_pct > 50 then raise exception 'The deposit is between 20%% and 50%%'; end if;
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Not a dealer'; end if;
  insert into public.dealer_money (ap_id, deposit_pct, updated_name) values (p_ap, p_pct, public.money_who())
    on conflict (ap_id) do update set deposit_pct = excluded.deposit_pct, updated_at = now(), updated_name = excluded.updated_name;
  select * into m from public.dealer_pay_terms where ap_id = p_ap and is_main;
  if m.id is null then
    select * into s from public.money_settings where id;
    insert into public.dealer_pay_terms (ap_id, name, deposit_pct, deposit_days, balance_days, is_main, updated_name)
    values (p_ap, case when p_pct >= 100 then '100% one-time payment' else p_pct::text || '% deposit, ' || (100 - p_pct)::text || '% balance' end, p_pct, coalesce(s.dealer_dep_days, 7), coalesce(s.balance_before_eta, 7), true, public.money_who())
    on conflict do nothing;
  else
    update public.dealer_pay_terms set deposit_pct = p_pct, updated_at = now(), updated_name = public.money_who() where id = m.id;
  end if;
end $$;

-- 3. issue the invoice with a chosen term and dates.
-- Same as before (file 99 and the live function) with these changes: the term, the invoice date (today or earlier, never later), the deposit % for this invoice,
-- the deposit due date and the balance due date can be given; what is not given comes from the term (the main one unless another is chosen).
create or replace function public.money_invoice(p_id uuid, p_term uuid, p_date date, p_pct numeric, p_deposit_due date, p_balance_due date) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; t public.dealer_pay_terms; pct numeric; c jsonb; no_ text;
        today date := public.money_today(); inv_day date; dep_due date; bal_due date;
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

  if o.ap_id is not null then
    if p_term is not null then
      select * into t from public.dealer_pay_terms where id = p_term and ap_id = o.ap_id;
      if t.id is null then raise exception 'That term does not belong to this dealer'; end if;
    else
      select * into t from public.dealer_pay_terms where ap_id = o.ap_id and is_main;
    end if;
    pct := coalesce(p_pct, t.deposit_pct, (select deposit_pct from public.dealer_money where ap_id = o.ap_id));
  else
    pct := coalesce(p_pct, o.dep_agreed);      -- someone with no account: the deposit agreed on the car file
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

-- the old call (no choices) is the new one with the main term and today
create or replace function public.money_invoice(p_id uuid) returns void
language sql security definer set search_path = public as $$
  select public.money_invoice(p_id, null::uuid, null::date, null::numeric, null::date, null::date)
$$;

do $$ declare f text;
begin
  foreach f in array array['dealer_term_save(uuid,uuid,text,numeric,int,int,boolean)', 'dealer_term_delete(uuid)', 'money_invoice(uuid,uuid,date,numeric,date,date)', 'money_invoice(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- check: the terms table, the main terms, the new function
select (select count(*) from public.dealer_pay_terms) as terms,
       (select count(*) from public.dealer_pay_terms where is_main) as main_terms,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'money_invoice') as money_invoice_versions;
