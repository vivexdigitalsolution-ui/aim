-- 94: Japan car files: the CIF confirmed for each dealer, sales commission on the mark-ups, and the boss view.
--
--   * The CIF rates table stays the guideline. Each dealer can have one CIF confirmed for them. It is put on their new bid orders,
--     except in a price band the table charges as a percentage (a single amount cannot stand for that). Staff can still change it on an order.
--   * Sales commission (yen), per salesperson: % of our body mark-up, % of the CIF mark-up (CIF charged less freight and insurance paid),
--     % of the inland mark-up (inland charged less inland transport paid), plus a fixed amount per car.
--   * Commission on a kept difference (won well below a hidden-price offer) is a switch, OFF until an admin turns it on.
--   * Only an admin sets the rates, approves and records payment. A salesperson sees their own commission on their own car.
--   * This is apart from the RM commission by role in Orders & money; the boss view shows both.
--
-- Run after 93, in the Japan Auction project > SQL Editor. Safe to run twice.

-- ── 1. the CIF confirmed for a dealer ──
create table if not exists public.dealer_cif (
  ap_id        uuid primary key references public.profiles(id) on delete cascade,
  cif_jpy      numeric(12,0) not null check (cif_jpy >= 0),
  confirmed_at timestamptz not null default now(),
  confirmed_by uuid references public.profiles(id) on delete set null default auth.uid()
);
alter table public.dealer_cif enable row level security;
drop policy if exists dealer_cif_desk on public.dealer_cif;
create policy dealer_cif_desk on public.dealer_cif for select to authenticated using (public.is_japan_desk());
revoke all on public.dealer_cif from anon, authenticated;
grant select on public.dealer_cif to authenticated;

-- Japan staff see the guideline and the confirmed amounts; only sales staff (staff and admin) change them
drop policy if exists cif_rates_japan on public.cif_rates;
create policy cif_rates_japan on public.cif_rates for select to authenticated using (public.is_japan());

-- does the guideline table charge a percentage at this price?
create or replace function public.cif_is_percent(p_price numeric) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select mode = 'percent' from public.cif_rates where active and from_jpy <= p_price and (to_jpy is null or p_price < to_jpy) order by from_jpy desc limit 1), false)
$$;
revoke all on function public.cif_is_percent(numeric) from public, anon, authenticated;

-- confirming (or changing) a dealer's CIF also updates their orders without a result that carry no amount of their own
create or replace function public.dealer_cif_set(p_ap uuid, p_cif numeric) returns void
language plpgsql security definer set search_path = public as $$
declare before_ numeric;
begin
  if not public.is_staff() then raise exception 'Only sales staff set a dealer''s CIF' using errcode = '42501'; end if;
  if p_cif is null or p_cif < 0 then raise exception 'Enter the CIF in yen'; end if;
  if not exists (select 1 from public.profiles where id = p_ap and role = 'ap_holder') then raise exception 'Not a dealer'; end if;
  select cif_jpy into before_ from public.dealer_cif where ap_id = p_ap;
  insert into public.dealer_cif (ap_id, cif_jpy) values (p_ap, p_cif)
    on conflict (ap_id) do update set cif_jpy = excluded.cif_jpy, confirmed_at = now(), confirmed_by = auth.uid();
  update public.bids set fixed_charge_jpy = p_cif
    where ap_id = p_ap and status in ('pending', 'placed') and (fixed_charge_jpy is null or fixed_charge_jpy = before_)
      and fixed_charge_jpy is distinct from p_cif and not public.cif_is_percent(coalesce(offer_jpy, max_bid_jpy));
end $$;
revoke all on function public.dealer_cif_set(uuid, numeric) from public, anon;
grant execute on function public.dealer_cif_set(uuid, numeric) to authenticated;

-- as in 91, and a new order starts with the dealer's confirmed CIF
create or replace function public.bids_terms() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.show_won_price := new.show_won_price or coalesce((select t.sees_won_price from public.dealer_terms t where t.ap_id = new.ap_id), false);
    if new.fixed_charge_jpy is null and not public.cif_is_percent(new.max_bid_jpy) then
      new.fixed_charge_jpy := (select c.cif_jpy from public.dealer_cif c where c.ap_id = new.ap_id);
    end if;
  elsif new.max_bid_jpy is distinct from old.max_bid_jpy and auth.uid() = new.ap_id then
    new.offer_jpy := null;
  end if;
  return new;
end $$;

-- as in 93, with each dealer's confirmed CIF
create or replace function public.japan_people() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return jsonb_build_object(
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email)) order by p.contact_name, p.email)
        from public.profiles p where p.role in ('admin', 'staff') and p.status = 'active'), '[]'::jsonb),
    'dealers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.company_name), ''), nullif(btrim(p.contact_name), ''), p.email), 'phone', coalesce(nullif(btrim(p.phone), ''), p.whatsapp),
          'sees_won_price', coalesce(t.sees_won_price, false), 'deposit_pct', m.deposit_pct, 'cif_jpy', c.cif_jpy, 'cif_confirmed_at', c.confirmed_at) order by coalesce(nullif(btrim(p.company_name), ''), p.contact_name, p.email))
        from public.profiles p left join public.dealer_terms t on t.ap_id = p.id left join public.dealer_money m on m.ap_id = p.id left join public.dealer_cif c on c.ap_id = p.id
        where p.role = 'ap_holder' and p.status = 'active'), '[]'::jsonb));
end $$;

-- ── 2. the day a car was won (the boss view goes by month) ──
alter table public.car_files add column if not exists won_at timestamptz;
create or replace function public.car_files_won_at() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.result <> 'won' then new.won_at := null;
  elsif new.won_at is null then new.won_at := coalesce((select decided_at from public.bids where id = new.bid_id), now());
  end if;
  return new;
end $$;
drop trigger if exists car_files_won_at_trg on public.car_files;
create trigger car_files_won_at_trg before insert or update on public.car_files for each row execute function public.car_files_won_at();
update public.car_files f set won_at = coalesce((select decided_at from public.bids b where b.id = f.bid_id), f.updated_at) where f.result = 'won' and f.won_at is null;

-- ── 3. commission ──
create table if not exists public.jp_comm_rates (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  body_pct   numeric not null default 0 check (body_pct between 0 and 100),
  cif_pct    numeric not null default 0 check (cif_pct between 0 and 100),
  inland_pct numeric not null default 0 check (inland_pct between 0 and 100),
  extra_jpy  numeric(12,0) not null default 0 check (extra_jpy >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.jp_comm_settings (
  id       boolean primary key default true check (id),
  use_kept boolean not null default false,
  kept_pct numeric not null default 0 check (kept_pct between 0 and 100)
);
insert into public.jp_comm_settings (id) values (true) on conflict (id) do nothing;
create table if not exists public.jp_comm_approvals (
  file_id        uuid primary key references public.car_files(id) on delete cascade,
  salesperson_id uuid references public.profiles(id) on delete set null,
  amount_jpy     numeric(12,0) not null check (amount_jpy >= 0),
  parts          jsonb not null,
  approved_at    timestamptz not null default now(),
  approved_by    uuid references public.profiles(id) on delete set null default auth.uid(),
  paid_on        date,
  paid_rm        numeric(12,2) check (paid_rm >= 0),
  bank_ref       text
);
do $$
declare t text;
begin
  foreach t in array array['jp_comm_rates', 'jp_comm_settings', 'jp_comm_approvals'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

-- the one place a car's commission is worked out. "why" lists what stops it being worked out
create or replace function public.jp_comm_calc(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  f public.car_files; r public.jp_comm_rates; s public.jp_comm_settings; all_in boolean; why text[] := '{}';
  freight numeric; has_freight boolean; inland_cost numeric; has_inland boolean; estimates int;
  body numeric; cif_up numeric; inland_up numeric; kept numeric := 0; c_body numeric; c_cif numeric; c_inland numeric; c_kept numeric := 0;
begin
  select * into f from public.car_files where id = p_file;
  if f.id is null or f.result <> 'won' then return null; end if;
  select * into s from public.jp_comm_settings where id;
  select * into r from public.jp_comm_rates where profile_id = f.salesperson_id;
  all_in := not f.sees_won_price and f.deal_basis = 'cif';
  select coalesce(sum(amount_jpy) filter (where item_key in ('ocean_freight', 'insurance')), 0), coalesce(bool_or(item_key = 'ocean_freight'), false),
         coalesce(sum(amount_jpy) filter (where item_key = 'land_transport'), 0), coalesce(bool_or(item_key = 'land_transport'), false),
         count(*) filter (where status = 'estimate' and item_key in ('ocean_freight', 'insurance', 'land_transport'))
    into freight, has_freight, inland_cost, has_inland, estimates
    from public.order_costs where file_id = f.id;
  if f.salesperson_id is null then why := why || 'no_salesperson'::text;
  elsif r.profile_id is null then why := why || 'no_rates'::text; end if;
  if not all_in and f.cif_charge_jpy is null then why := why || 'no_cif'::text; end if;
  if coalesce(f.cif_charge_jpy, 0) > 0 and not has_freight then why := why || 'no_freight_cost'::text; end if;
  if coalesce(f.inland_charge_jpy, 0) > 0 and not has_inland then why := why || 'no_inland_cost'::text; end if;
  -- the body mark-up is earned when it is inside a hidden-price offer, or charged on top
  body := case when not f.sees_won_price or f.body_on_top then coalesce(f.body_markup_jpy, 0) else 0 end;
  cif_up := greatest(coalesce(f.cif_charge_jpy, 0) - freight, 0);
  inland_up := greatest(coalesce(f.inland_charge_jpy, 0) - inland_cost, 0);
  if not f.sees_won_price then
    kept := greatest(coalesce(f.offer_jpy, 0) - coalesce(f.won_price_jpy, 0) - body - case when all_in then coalesce(f.cif_charge_jpy, 0) + coalesce(f.inland_charge_jpy, 0) else 0 end, 0);
  end if;
  c_body := round(body * coalesce(r.body_pct, 0) / 100);
  c_cif := round(cif_up * coalesce(r.cif_pct, 0) / 100);
  c_inland := round(inland_up * coalesce(r.inland_pct, 0) / 100);
  if s.use_kept then c_kept := round(kept * s.kept_pct / 100); end if;
  return jsonb_build_object('ok', cardinality(why) = 0, 'why', to_jsonb(why), 'estimates', estimates,
    'body_markup', body, 'cif_markup', cif_up, 'inland_markup', inland_up, 'kept', kept, 'kept_counts', s.use_kept,
    'body', c_body, 'cif', c_cif, 'inland', c_inland, 'extra', coalesce(r.extra_jpy, 0), 'kept_com', c_kept,
    'total', c_body + c_cif + c_inland + coalesce(r.extra_jpy, 0) + c_kept);
end $$;
revoke all on function public.jp_comm_calc(uuid) from public, anon, authenticated;

-- one car: an admin, or the salesperson of that car. Anyone else gets nothing
create or replace function public.jp_comm_for(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f public.car_files;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file;
  if f.id is null or not (public.is_admin() or f.salesperson_id = auth.uid()) then return null; end if;
  return jsonb_build_object('calc', public.jp_comm_calc(f.id),
    'approval', (select jsonb_build_object('amount_jpy', a.amount_jpy, 'approved_at', a.approved_at, 'paid_on', a.paid_on, 'bank_ref', a.bank_ref) from public.jp_comm_approvals a where a.file_id = f.id));
end $$;
revoke all on function public.jp_comm_for(uuid) from public, anon;
grant execute on function public.jp_comm_for(uuid) to authenticated;

create or replace function public.jp_comm_setup_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin sees the commission setup' using errcode = '42501'; end if;
  return jsonb_build_object(
    'settings', (select jsonb_build_object('use_kept', use_kept, 'kept_pct', kept_pct) from public.jp_comm_settings where id),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email),
          'set', r.profile_id is not null, 'body_pct', r.body_pct, 'cif_pct', r.cif_pct, 'inland_pct', r.inland_pct, 'extra_jpy', r.extra_jpy) order by p.contact_name, p.email)
        from public.profiles p left join public.jp_comm_rates r on r.profile_id = p.id
        where p.role in ('admin', 'staff') and p.status = 'active'), '[]'::jsonb));
end $$;
revoke all on function public.jp_comm_setup_get() from public, anon;
grant execute on function public.jp_comm_setup_get() to authenticated;

-- p = { settings: {use_kept, kept_pct}, people: [{id, set, body_pct, cif_pct, inland_pct, extra_jpy}] }. set=false removes that person's rates
create or replace function public.jp_comm_setup_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r record; s jsonb := p -> 'settings';
begin
  if not public.is_admin() then raise exception 'Only an admin changes the commission setup' using errcode = '42501'; end if;
  if s is not null then
    update public.jp_comm_settings set use_kept = coalesce((s ->> 'use_kept')::boolean, use_kept), kept_pct = coalesce((nullif(s ->> 'kept_pct', ''))::numeric, kept_pct) where id;
  end if;
  for r in select * from jsonb_to_recordset(coalesce(p -> 'people', '[]')) as x(id uuid, set boolean, body_pct numeric, cif_pct numeric, inland_pct numeric, extra_jpy numeric) loop
    if not exists (select 1 from public.profiles where id = r.id and role in ('admin', 'staff')) then raise exception 'Staff accounts only'; end if;
    if r.set is false then delete from public.jp_comm_rates where profile_id = r.id;
    else
      insert into public.jp_comm_rates (profile_id, body_pct, cif_pct, inland_pct, extra_jpy)
      values (r.id, coalesce(r.body_pct, 0), coalesce(r.cif_pct, 0), coalesce(r.inland_pct, 0), coalesce(r.extra_jpy, 0))
      on conflict (profile_id) do update set body_pct = excluded.body_pct, cif_pct = excluded.cif_pct, inland_pct = excluded.inland_pct, extra_jpy = excluded.extra_jpy, updated_at = now();
    end if;
  end loop;
end $$;
revoke all on function public.jp_comm_setup_save(jsonb) from public, anon;
grant execute on function public.jp_comm_setup_save(jsonb) to authenticated;

-- p_expected: the amount on the admin's screen, so that nothing is approved that has changed since
create or replace function public.jp_comm_approve(p_file uuid, p_expected numeric) returns void
language plpgsql security definer set search_path = public as $$
declare f public.car_files; c jsonb;
begin
  if not public.is_admin() then raise exception 'Only an admin approves commission' using errcode = '42501'; end if;
  select * into f from public.car_files where id = p_file for update;
  c := public.jp_comm_calc(p_file);
  if c is null then raise exception 'Only a won car earns commission'; end if;
  if not (c ->> 'ok')::boolean then raise exception 'The commission cannot be worked out yet: complete the car file first'; end if;
  if exists (select 1 from public.jp_comm_approvals where file_id = p_file) then raise exception 'Approved already'; end if;
  if p_expected is distinct from (c ->> 'total')::numeric then raise exception 'The amount has changed: look again'; end if;
  insert into public.jp_comm_approvals (file_id, salesperson_id, amount_jpy, parts) values (p_file, f.salesperson_id, (c ->> 'total')::numeric, c);
end $$;
revoke all on function public.jp_comm_approve(uuid, numeric) from public, anon;
grant execute on function public.jp_comm_approve(uuid, numeric) to authenticated;

create or replace function public.jp_comm_withdraw(p_file uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin takes an approval back' using errcode = '42501'; end if;
  delete from public.jp_comm_approvals where file_id = p_file and paid_on is null;
  if not found then raise exception 'Nothing to take back (a paid commission stays)'; end if;
end $$;
revoke all on function public.jp_comm_withdraw(uuid) from public, anon;
grant execute on function public.jp_comm_withdraw(uuid) to authenticated;

create or replace function public.jp_comm_paid(p_file uuid, p_paid_on date, p_ref text, p_rm numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin records a payment' using errcode = '42501'; end if;
  if p_paid_on is null or p_paid_on > public.money_today() then raise exception 'Enter the day it was paid'; end if;
  if nullif(btrim(p_ref), '') is null then raise exception 'Enter the bank reference'; end if;
  update public.jp_comm_approvals set paid_on = p_paid_on, bank_ref = btrim(p_ref), paid_rm = p_rm where file_id = p_file and paid_on is null;
  if not found then raise exception 'Approve it first (or it is already paid)'; end if;
end $$;
revoke all on function public.jp_comm_paid(uuid, date, text, numeric) from public, anon;
grant execute on function public.jp_comm_paid(uuid, date, text, numeric) to authenticated;

-- ── 4. the boss view: the cars won in one month, plus any approved commission still unpaid ──
create or replace function public.jp_boss(p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare from_ date := date_trunc('month', coalesce(p_month, public.money_today()))::date;
begin
  if not public.is_admin() then raise exception 'Only an admin sees the boss view' using errcode = '42501'; end if;
  return jsonb_build_object('month', from_,
    'cars', coalesce((select jsonb_agg(jsonb_build_object(
        'file', to_jsonb(f), 'salesperson', (select coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email) from public.profiles p where p.id = f.salesperson_id),
        'costs', coalesce((select jsonb_agg(jsonb_build_object('amount_jpy', c.amount_jpy, 'refundable_jpy', c.refundable_jpy, 'refund_status', c.refund_status, 'status', c.status)) from public.order_costs c where c.file_id = f.id), '[]'::jsonb),
        'invoice', public.car_file_invoice(f.id),
        'commission', public.jp_comm_calc(f.id),
        'approval', (select to_jsonb(a) - 'parts' from public.jp_comm_approvals a where a.file_id = f.id),
        'roles_rm', coalesce((select sum(x.amount) from public.money_orders o cross join lateral public.comm_calc(o.id) x
              where (o.file_id = f.id or (f.bid_id is not null and o.bid_id = f.bid_id)) and x.state not in ('cancelled', 'none', 'taken back', 'to take back')), 0)
      ) order by f.won_at desc)
      from public.car_files f
      where f.result = 'won' and (f.won_at at time zone 'Asia/Kuala_Lumpur')::date >= from_ and (f.won_at at time zone 'Asia/Kuala_Lumpur')::date < (from_ + interval '1 month')::date), '[]'::jsonb),
    'unpaid', coalesce((select jsonb_agg(jsonb_build_object('file_id', f.id, 'no', f.no, 'car', concat_ws(' ', f.brand, f.model), 'result', f.result, 'amount_jpy', a.amount_jpy, 'approved_at', a.approved_at,
          'salesperson', (select coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email) from public.profiles p where p.id = a.salesperson_id)) order by a.approved_at)
        from public.jp_comm_approvals a join public.car_files f on f.id = a.file_id where a.paid_on is null), '[]'::jsonb),
    'refunds_waiting', coalesce((select sum(c.refundable_jpy) from public.order_costs c join public.car_files f on f.id = c.file_id where f.result = 'won' and c.refund_status = 'waiting'), 0));
end $$;
revoke all on function public.jp_boss(date) from public, anon;
grant execute on function public.jp_boss(date) to authenticated;

notify pgrst, 'reload schema';

-- check: every column should say true
select to_regclass('public.dealer_cif') is not null and to_regclass('public.jp_comm_approvals') is not null as tables_added,
       not (select use_kept from public.jp_comm_settings where id) as kept_difference_off,
       not exists (select 1 from public.car_files where result = 'won' and won_at is null) as won_cars_dated,
       not has_function_privilege('authenticated', 'public.jp_comm_calc(uuid)', 'execute') as helper_locked,
       not has_function_privilege('anon', 'public.dealer_cif_set(uuid, numeric)', 'execute') and not has_function_privilege('anon', 'public.jp_boss(date)', 'execute') as closed_to_visitors;
