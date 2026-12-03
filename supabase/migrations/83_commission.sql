-- 83: commission on each car, and company stock orders.   Run in the Japan Auction project > SQL Editor, after 82. Safe to run again.
--   An admin keeps the roles and amounts (RM). Each order keeps its own copy, so a changed amount applies to new orders only.
--   Company roles are earned when the car reaches the point set for that kind of order; sales and referral when it is delivered and paid.
--   A cancelled order earns nothing; anything already paid on it is taken off the person's next payment.
--   Only admins see everybody's commission; everyone else sees their own through comm_mine().

-- ── 1. Orders: company stock, the yard date, the discount ──
alter table public.money_orders drop constraint if exists money_orders_kind_check;
alter table public.money_orders add constraint money_orders_kind_check check (kind in ('dealer', 'customer', 'stock'));
alter table public.money_orders add column if not exists yard_on  date;                       -- reached the yard or the Japan office
alter table public.money_orders add column if not exists discount numeric check (discount >= 0);
alter table public.money_orders add column if not exists is_stock boolean not null default false;   -- bought as company stock, even after it is sold

-- ── 2. People, roles, settings, the lines on each order, payments ──
create table if not exists public.comm_people (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  profile_id uuid unique references public.profiles(id) on delete set null,   -- empty: someone without a sign-in
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.comm_roles (
  id             uuid primary key default gen_random_uuid(),
  name           text not null,
  kind           text not null default 'company' check (kind in ('company', 'sales', 'referral')),
  calc           text not null default 'fixed' check (calc in ('fixed', 'percent')),   -- percent: of the car body price after discount
  amt_dealer     numeric check (amt_dealer >= 0),                             -- empty: this role earns nothing on that kind of order
  amt_customer   numeric check (amt_customer >= 0),
  amt_stock      numeric check (amt_stock >= 0),
  tick_label     text,                                                        -- a tick on the order gives the higher amount
  tick_amount    numeric check (tick_amount >= 0),
  tick_on_stock  boolean not null default false,                              -- already ticked on a company stock order
  usual_person   uuid references public.comm_people(id) on delete set null,
  sort           int not null default 0,
  active         boolean not null default true
);
create table if not exists public.comm_settings (
  id              boolean primary key default true check (id),
  point_dealer    text not null default 'port' check (point_dealer in ('port', 'yard', 'delivered')),
  point_customer  text not null default 'yard' check (point_customer in ('port', 'yard', 'delivered')),
  point_stock     text not null default 'yard' check (point_stock in ('port', 'yard', 'delivered')),
  referral_months int  not null default 12 check (referral_months between 1 and 120),
  updated_at      timestamptz not null default now(),
  updated_name    text
);
insert into public.comm_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.comm_payouts (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references public.comm_people(id),
  amount      numeric not null check (amount >= 0),                           -- what went through the bank
  taken_back  numeric not null default 0,                                     -- deducted for cancelled orders paid earlier
  paid_on     date not null,
  bank_ref    text not null,
  paid_name   text,
  created_at  timestamptz not null default now()
);
create table if not exists public.comm_lines (
  id              uuid primary key default gen_random_uuid(),
  order_id        uuid not null references public.money_orders(id) on delete restrict,
  role_id         uuid references public.comm_roles(id) on delete set null,
  role_name       text not null,
  kind            text not null,
  calc            text not null,
  base            numeric not null,
  tick_label      text,
  tick_amount     numeric,
  tick            boolean not null default false,
  person_id       uuid references public.comm_people(id),
  override        numeric check (override >= 0),
  override_reason text,
  sort            int not null default 0,
  approved_amount numeric,
  approved_person uuid references public.comm_people(id),
  approved_at     timestamptz,
  approved_name   text,
  approved_self   boolean not null default false,                             -- an admin approved their own
  payout_id       uuid references public.comm_payouts(id),
  takeback_id     uuid references public.comm_payouts(id),                    -- the later payment it was taken off
  unique (order_id, role_id)
);
create index if not exists comm_lines_order_idx on public.comm_lines (order_id);
create index if not exists comm_lines_person_idx on public.comm_lines (approved_person);

do $$
declare t text;
begin
  foreach t in array array['comm_people', 'comm_roles', 'comm_settings', 'comm_lines', 'comm_payouts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

-- the roles agreed on 3 December 2026; only on a first run
do $$
declare masaki uuid;
begin
  if exists (select 1 from public.comm_roles) then return; end if;
  insert into public.comm_people (name) values ('Masaki') returning id into masaki;
  insert into public.comm_roles (name, kind, calc, amt_dealer, amt_customer, amt_stock, tick_label, tick_amount, tick_on_stock, usual_person, sort) values
    ('Masaki', 'company', 'fixed', 250, 250, 250, 'Masaki case', 500, false, masaki, 1),
    ('Monitor', 'company', 'fixed', 100, 100, 100, null, null, false, null, 2),
    ('Programmer', 'company', 'fixed', 200, 200, 200, null, null, false, null, 3),
    ('Case person', 'company', 'fixed', 350, 350, 350, 'PAW stock', 500, true, null, 4),
    ('Bid / Buy', 'company', 'fixed', 200, 200, 200, null, null, false, null, 5),
    ('Process person', 'company', 'fixed', 250, 250, 250, null, null, false, null, 6),
    ('Account', 'company', 'fixed', 15, 15, 15, null, null, false, null, 7),
    ('Sales person', 'sales', 'percent', null, 1, 1, null, null, false, null, 8),
    ('Referral', 'referral', 'fixed', 250, 250, 250, null, null, false, null, 9);
end $$;

-- ── 3. Helpers (not callable from a browser) ──
-- gives an order the lines it does not have yet, at today's amounts
create or replace function public.comm_make(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null then return; end if;
  insert into public.comm_lines (order_id, role_id, role_name, kind, calc, base, tick_label, tick_amount, tick, person_id, sort)
  select o.id, r.id, r.name, r.kind, r.calc,
         case when o.is_stock then r.amt_stock when o.kind = 'dealer' then r.amt_dealer else r.amt_customer end,
         r.tick_label, r.tick_amount, coalesce(r.tick_on_stock and o.is_stock, false), case when r.kind = 'referral' then null else r.usual_person end, r.sort
  from public.comm_roles r
  where r.active and (case when o.is_stock then r.amt_stock when o.kind = 'dealer' then r.amt_dealer else r.amt_customer end) is not null
    and (o.kind <> 'stock' or r.kind = 'company')            -- sales and referral start when the stock car is sold
  on conflict (order_id, role_id) do nothing;
end $$;

create or replace function public.comm_new_order() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.comm_make(new.id);
  return new;
end $$;
drop trigger if exists comm_new_order_trg on public.money_orders;
create trigger comm_new_order_trg after insert on public.money_orders for each row execute function public.comm_new_order();

-- who gets the referral on this order, and if nobody, why (the introducer programme, migration 84, replaces this)
create or replace function public.comm_referral(p_order uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select jsonb_build_object('person', null, 'note', 'no introducer') $$;

-- every line of an order with what it is worth and where it stands (the one place this is worked out)
create or replace function public.comm_calc(p_order uuid) returns table (
  id uuid, role_name text, kind text, calc text, base numeric, tick_label text, tick_amount numeric, tick boolean,
  person_id uuid, person text, amount numeric, override numeric, override_reason text, sort int,
  state text, earned_on date, note text, approved_name text, approved_self boolean, paid_on date, bank_ref text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  o public.money_orders; s public.comm_settings; c jsonb; ref jsonb; point_ text; company_on date; full_on date; void_ boolean; body numeric;
begin
  select * into o from public.money_orders m where m.id = p_order;
  if o.id is null then return; end if;
  select * into s from public.comm_settings x where x.id;
  c := public.money_calc(o.id);
  ref := public.comm_referral(o.id);
  void_ := o.status in ('cancelled', 'resold');
  -- delivered and paid in full: the later of the delivery and the last money
  if o.kind <> 'stock' and o.delivered_on is not null and (c ->> 'total')::numeric > 0 and (c ->> 'net')::numeric >= (c ->> 'total')::numeric then
    full_on := greatest(o.delivered_on, (select max(p.paid_on) from public.money_payments p where p.order_id = o.id and p.status = 'confirmed'));
  end if;
  point_ := case when o.is_stock then s.point_stock when o.kind = 'dealer' then s.point_dealer else s.point_customer end;
  company_on := case point_ when 'port' then o.arrived_on when 'yard' then o.yard_on else full_on end;
  body := greatest(coalesce(o.body_price, 0) - coalesce(o.discount, 0), 0);

  return query
  with x as (
    select l.*,
      case when l.kind = 'referral' then (ref ->> 'person')::uuid else l.person_id end as who,
      case when l.override is not null then l.override
           when l.calc = 'percent' then round(l.base * body / 100, 2)
           when l.tick and l.tick_amount is not null then l.tick_amount
           else l.base end as worth,
      case when l.kind = 'company' then company_on else full_on end as due_on
    from public.comm_lines l where l.order_id = o.id)
  select x.id, x.role_name, x.kind, x.calc, x.base, x.tick_label, x.tick_amount, x.tick,
    coalesce(x.approved_person, x.who),
    (select p.name from public.comm_people p where p.id = coalesce(x.approved_person, x.who)),
    coalesce(x.approved_amount, case when x.kind = 'referral' and x.who is null then 0 else x.worth end),
    x.override, x.override_reason, x.sort,
    case
      when x.takeback_id is not null then 'taken back'
      when x.payout_id is not null then case when void_ then 'to take back' else 'paid' end
      when void_ then 'cancelled'
      when x.approved_at is not null then 'approved'
      when x.kind = 'referral' and x.who is null then 'none'
      when x.worth = 0 then 'none'
      when x.due_on is null then 'waiting'
      when x.who is null then 'no person'
      else 'earned' end,
    x.due_on,
    case when x.kind = 'referral' then ref ->> 'note' end,
    x.approved_name, x.approved_self,
    (select y.paid_on from public.comm_payouts y where y.id = x.payout_id),
    (select y.bank_ref from public.comm_payouts y where y.id = x.payout_id)
  from x order by x.sort, x.role_name;
end $$;

-- ── 4. Setup (admin) ──
create or replace function public.comm_setup_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  return jsonb_build_object(
    'settings', (select to_jsonb(s) - 'id' from public.comm_settings s where s.id),
    'roles', coalesce((select jsonb_agg(to_jsonb(r) order by r.sort, r.name) from public.comm_roles r), '[]'),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'profile_id', p.profile_id, 'active', p.active) order by p.name) from public.comm_people p), '[]'),
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'name', coalesce(nullif(q.contact_name, ''), nullif(q.company_name, ''), q.email), 'email', q.email) order by q.email)
       from public.profiles q where q.role in ('admin', 'staff') and q.status = 'active'), '[]'));
end $$;

create or replace function public.comm_setup_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r record; s jsonb := p -> 'settings'; rid uuid; kind_ text;
begin
  perform public.money_need_admin();
  if s is not null then
    update public.comm_settings set
      point_dealer = coalesce(s ->> 'point_dealer', point_dealer), point_customer = coalesce(s ->> 'point_customer', point_customer),
      point_stock = coalesce(s ->> 'point_stock', point_stock), referral_months = coalesce((nullif(s ->> 'referral_months', ''))::int, referral_months),
      updated_at = now(), updated_name = public.money_who()
    where id;
  end if;
  for r in select * from jsonb_to_recordset(coalesce(p -> 'roles', '[]')) as x(id uuid, name text, amt_dealer numeric, amt_customer numeric, amt_stock numeric, tick_label text, tick_amount numeric, tick_on_stock boolean, usual_person uuid, active boolean, sort int) loop
    if btrim(coalesce(r.name, '')) = '' then raise exception 'Every role needs a name'; end if;
    if (nullif(btrim(r.tick_label), '') is null) <> (r.tick_amount is null) then raise exception '%: a tick needs both a name and an amount', r.name; end if;
    rid := r.id;
    if rid is null then
      insert into public.comm_roles (name, sort) values (btrim(r.name), coalesce(r.sort, 100)) returning id into rid;
    end if;
    select kind into kind_ from public.comm_roles where id = rid;
    if kind_ is null then raise exception 'Role not found'; end if;
    if kind_ = 'sales' and greatest(coalesce(r.amt_dealer, 0), coalesce(r.amt_customer, 0), coalesce(r.amt_stock, 0)) > 100 then raise exception 'A percentage cannot be above 100'; end if;
    update public.comm_roles set name = btrim(r.name), amt_dealer = r.amt_dealer, amt_customer = r.amt_customer, amt_stock = r.amt_stock,
      tick_label = nullif(btrim(r.tick_label), ''), tick_amount = r.tick_amount, tick_on_stock = coalesce(r.tick_on_stock, false),
      usual_person = r.usual_person, active = coalesce(r.active, true)
    where id = rid;
  end loop;
end $$;

create or replace function public.comm_person_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := (nullif(p ->> 'id', ''))::uuid; acc uuid := (nullif(p ->> 'profile_id', ''))::uuid; name_ text := btrim(coalesce(p ->> 'name', ''));
begin
  perform public.money_need_admin();
  if name_ = '' then raise exception 'Enter the name'; end if;
  if acc is not null and exists (select 1 from public.comm_people where profile_id = acc and id is distinct from pid) then raise exception 'That sign-in already belongs to another name'; end if;
  if pid is null then
    insert into public.comm_people (name, profile_id) values (name_, acc) returning id into pid;
  else
    update public.comm_people set name = name_, profile_id = acc, active = coalesce((p ->> 'active')::boolean, active) where id = pid;
  end if;
  return pid;
end $$;

-- ── 5. One order (admin) ──
create or replace function public.comm_order_get(p_order uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.money_orders;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_order;
  if o.id is null then raise exception 'Order not found'; end if;
  perform public.comm_make(o.id);
  return jsonb_build_object('kind', o.kind, 'is_stock', o.is_stock, 'status', o.status, 'body_price', o.body_price, 'discount', o.discount,
    'lines', coalesce((select jsonb_agg(to_jsonb(x)) from public.comm_calc(o.id) x), '[]'),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name) from public.comm_people p where p.active), '[]'),
    'points', (select jsonb_build_object('company', case when o.is_stock then s.point_stock when o.kind = 'dealer' then s.point_dealer else s.point_customer end) from public.comm_settings s where s.id));
end $$;

create or replace function public.comm_order_save(p_order uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; r record; l public.comm_lines; n int := 0;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.status in ('cancelled', 'resold') then raise exception 'A cancelled order earns no commission'; end if;
  if p ? 'discount' then
    if o.kind <> 'customer' then raise exception 'Only a sale to a customer has a discount'; end if;
    update public.money_orders set discount = (nullif(p ->> 'discount', ''))::numeric where id = o.id;
  end if;
  if coalesce((p ->> 'refresh')::boolean, false) then
    delete from public.comm_lines where order_id = o.id and approved_at is null and payout_id is null;
    perform public.comm_make(o.id);
  end if;
  for r in select value as v from jsonb_array_elements(coalesce(p -> 'lines', '[]')) loop
    select * into l from public.comm_lines where id = (r.v ->> 'id')::uuid and order_id = o.id;
    if l.id is null then raise exception 'That line is not on this order'; end if;
    if l.approved_at is not null then raise exception '% is approved already: take the approval back first', l.role_name; end if;
    if r.v ? 'override' and nullif(r.v ->> 'override', '') is not null and btrim(coalesce(r.v ->> 'override_reason', l.override_reason, '')) = '' then
      raise exception '%: say why the amount is changed', l.role_name; end if;
    update public.comm_lines set
      person_id = case when r.v ? 'person_id' and l.kind <> 'referral' then (nullif(r.v ->> 'person_id', ''))::uuid else person_id end,
      tick = coalesce((r.v ->> 'tick')::boolean, tick),
      override = case when r.v ? 'override' then (nullif(r.v ->> 'override', ''))::numeric else override end,
      override_reason = case when r.v ? 'override' and nullif(r.v ->> 'override', '') is null then null when r.v ? 'override_reason' then nullif(btrim(r.v ->> 'override_reason'), '') else override_reason end
    where id = l.id;
    n := n + 1;
  end loop;
  perform public.money_log(o.id, 'Commission saved');
end $$;

-- ── 6. The list, approval, payment (admin) ──
create or replace function public.comm_list(p_month text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare from_ date; to_ date;
begin
  perform public.money_need_admin();
  if coalesce(p_month, '') <> '' then from_ := (p_month || '-01')::date; to_ := (from_ + interval '1 month')::date; end if;
  return jsonb_build_object('today', public.money_today(), 'lines', coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'order_id', o.id, 'order_no', o.no, 'car', o.car, 'party', o.party_name, 'role', c.role_name, 'kind', c.kind,
        'person_id', c.person_id, 'person', c.person, 'amount', c.amount, 'state', c.state, 'earned_on', c.earned_on, 'approved_name', c.approved_name,
        'self', c.approved_self, 'paid_on', c.paid_on, 'bank_ref', c.bank_ref, 'also_closer', c.kind = 'sales' and exists (select 1 from public.comm_calc(o.id) z where z.kind = 'referral' and z.person_id = c.person_id and z.state <> 'none')) order by c.earned_on, o.no, c.sort)
    from public.money_orders o cross join lateral public.comm_calc(o.id) c
    where c.state in ('earned', 'approved', 'paid', 'to take back', 'taken back', 'no person')
      and case when from_ is null then c.state in ('earned', 'approved', 'to take back', 'no person') else c.earned_on >= from_ and c.earned_on < to_ end), '[]'));
end $$;

create or replace function public.comm_approve(p_lines uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare l public.comm_lines; c record; n int := 0; mine uuid;
begin
  perform public.money_need_admin();
  select id into mine from public.comm_people where profile_id = auth.uid();
  for l in select * from public.comm_lines where id = any (p_lines) for update loop
    select * into c from public.comm_calc(l.order_id) x where x.id = l.id;
    if c.state is distinct from 'earned' then raise exception '% is not waiting for approval', l.role_name; end if;
    update public.comm_lines set approved_amount = c.amount, approved_person = c.person_id, approved_at = now(), approved_name = public.money_who(),
      approved_self = coalesce(c.person_id = mine, false) where id = l.id;
    perform public.money_log(l.order_id, 'Commission approved: ' || l.role_name || ', ' || c.person || ', ' || public.money_fmt('MYR', c.amount)
      || case when c.person_id = mine then ' (their own approval)' else '' end);
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.comm_unapprove(p_line uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.comm_lines;
begin
  perform public.money_need_admin();
  select * into l from public.comm_lines where id = p_line for update;
  if l.id is null or l.approved_at is null or l.payout_id is not null then raise exception 'Only an approved, unpaid line can be taken back'; end if;
  update public.comm_lines set approved_amount = null, approved_person = null, approved_at = null, approved_name = null, approved_self = false where id = l.id;
  perform public.money_log(l.order_id, 'Commission approval taken back: ' || l.role_name);
end $$;

-- one bank payment to one person: the chosen approved lines, less anything paid earlier on orders since cancelled
create or replace function public.comm_pay(p_person uuid, p_lines uuid[], p_paid_on date, p_ref text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.comm_lines; total numeric := 0; back numeric := 0; pid uuid; backs uuid[] := '{}'; r record; who text; used numeric := 0;
begin
  perform public.money_need_admin();
  select name into who from public.comm_people where id = p_person;
  if who is null then raise exception 'Person not found'; end if;
  if btrim(coalesce(p_ref, '')) = '' then raise exception 'Enter the bank reference'; end if;
  if p_paid_on is null or p_paid_on > public.money_today() then raise exception 'Enter the day the money was sent'; end if;
  if exists (select 1 from public.comm_payouts where upper(bank_ref) = upper(btrim(p_ref))) then raise exception 'This bank reference is already used'; end if;
  for l in select * from public.comm_lines where id = any (p_lines) for update loop
    if l.approved_person is distinct from p_person or l.payout_id is not null then raise exception '% cannot be paid to %', l.role_name, who; end if;
    if exists (select 1 from public.money_orders o where o.id = l.order_id and o.status in ('cancelled', 'resold')) then raise exception 'An order on this payment is cancelled'; end if;
    total := total + l.approved_amount;
  end loop;
  if total <= 0 then raise exception 'Choose the approved lines to pay'; end if;
  -- take back whole lines, oldest first, as far as this payment covers them
  for r in select c.id, c.approved_amount from public.comm_lines c join public.money_orders o on o.id = c.order_id
           where c.approved_person = p_person and c.payout_id is not null and c.takeback_id is null and o.status in ('cancelled', 'resold') order by o.closed_on, c.sort loop
    if back + r.approved_amount <= total then back := back + r.approved_amount; backs := backs || r.id; end if;
  end loop;
  insert into public.comm_payouts (person_id, amount, taken_back, paid_on, bank_ref, paid_name) values (p_person, total - back, back, p_paid_on, btrim(p_ref), public.money_who()) returning id into pid;
  update public.comm_lines set payout_id = pid where id = any (p_lines);
  update public.comm_lines set takeback_id = pid where id = any (backs);
  return jsonb_build_object('paid', total - back, 'taken_back', back);
end $$;

-- ── 7. Everyone: their own commission only ──
create or replace function public.comm_mine() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid; staff boolean := public.is_staff();
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select id into me from public.comm_people where profile_id = auth.uid();
  return jsonb_build_object('known', me is not null, 'today', public.money_today(), 'lines', coalesce((
    select jsonb_agg(jsonb_build_object('order_no', case when staff or c.kind <> 'referral' then o.no end, 'car', o.car, 'role', c.role_name, 'kind', c.kind,
        'amount', c.amount, 'state', case when c.state = 'no person' then 'waiting' else c.state end, 'earned_on', c.earned_on, 'paid_on', c.paid_on) order by c.earned_on desc nulls first, o.no)
    from public.money_orders o cross join lateral public.comm_calc(o.id) c
    where me is not null and c.person_id = me and c.state not in ('none', 'cancelled')), '[]'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('paid_on', y.paid_on, 'amount', y.amount, 'taken_back', y.taken_back, 'bank_ref', y.bank_ref) order by y.paid_on desc, y.created_at desc) from public.comm_payouts y where y.person_id = me), '[]'));
end $$;

-- ── 8. Company stock: make one, and sell it to an end user ──
create or replace function public.money_order_new_stock(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare new_id uuid;
begin
  perform public.money_need_staff();
  if btrim(coalesce(p ->> 'car', '')) = '' then raise exception 'Say which car'; end if;
  insert into public.money_orders (no, kind, currency, is_stock, party_name, car, bought_on, note, created_name)
  values ('S-' || lpad(nextval('public.money_order_seq')::text, 4, '0'), 'stock', 'MYR', true, 'Company stock', btrim(p ->> 'car'),
          (nullif(p ->> 'bought_on', ''))::date, nullif(btrim(p ->> 'note'), ''), public.money_who())
  returning id into new_id;
  perform public.money_log(new_id, 'Company stock order made');
  return new_id;
end $$;

-- the stock order becomes the end user's order: money is then collected as for any customer. The company roles stay as they are
create or replace function public.money_stock_sell(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; pt text := coalesce(nullif(p ->> 'pay_type', ''), 'cash'); mode_ text;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'stock' or o.status <> 'open' then raise exception 'Only an open company stock car can be sold'; end if;
  select * into s from public.money_settings where id;
  if btrim(coalesce(p ->> 'party_name', '')) = '' then raise exception 'Enter the buyer''s name'; end if;
  if pt not in ('cash', 'loan') then raise exception 'Cash or loan'; end if;
  if coalesce((nullif(p ->> 'body_price', ''))::numeric, 0) <= 0 or coalesce((nullif(p ->> 'total_price', ''))::numeric, 0) <= 0 then raise exception 'Enter the body price and the on-the-road price'; end if;
  mode_ := coalesce(nullif(p ->> 'dep_mode', ''), s.cust_dep_mode);
  update public.money_orders set kind = 'customer', party_name = btrim(p ->> 'party_name'), party_phone = nullif(btrim(p ->> 'party_phone'), ''), pay_type = pt,
    body_price = (p ->> 'body_price')::numeric, discount = (nullif(p ->> 'discount', ''))::numeric, total_price = (p ->> 'total_price')::numeric, dep_mode = mode_,
    dep_value = coalesce((nullif(p ->> 'dep_value', ''))::numeric, case when mode_ = s.cust_dep_mode then s.cust_dep_value end),
    booking_amount = case when pt = 'loan' then coalesce((nullif(p ->> 'booking_amount', ''))::numeric, s.booking_default) end
  where id = o.id;
  if exists (select 1 from public.money_orders where id = o.id and (dep_value is null or (dep_mode = 'percent' and dep_value > 100))) then raise exception 'Enter the deposit: an amount, or a percentage up to 100'; end if;
  perform public.comm_make(o.id);                 -- adds sales and referral
  perform public.money_log(o.id, 'Company stock car sold to ' || btrim(p ->> 'party_name'));
end $$;

-- ── 9. As in 80, plus company stock (its own stage), the yard date and the discount ──
create or replace function public.money_calc(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  o public.money_orders; s public.money_settings; today date := public.money_today();
  total numeric; paid numeric; refunded numeric; net numeric; waiting numeric; waiting_n int;
  dep numeric := 0; dep_left numeric := 0; book_left numeric := 0; out_ numeric := 0;
  next_what text; next_amount numeric; next_due date; late int := 0; stage text; refund_due numeric := 0; dep_open boolean;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null then return null; end if;
  select * into s from public.money_settings where id;
  if o.kind = 'dealer' then select coalesce(sum(amount), 0) into total from public.money_charges where order_id = o.id;
  else total := coalesce(o.total_price, 0); end if;
  select coalesce(sum(amount) filter (where status = 'confirmed' and kind <> 'refund'), 0),
         coalesce(sum(amount) filter (where status = 'confirmed' and kind = 'refund'), 0),
         coalesce(sum(amount) filter (where status in ('waiting', 'recorded')), 0),
         count(*) filter (where status in ('waiting', 'recorded'))
    into paid, refunded, waiting, waiting_n from public.money_payments where order_id = o.id;
  net := paid - refunded;
  if o.dep_mode = 'amount' then dep := coalesce(o.dep_value, 0);
  elsif o.dep_mode = 'percent' then dep := round(coalesce(case when o.kind = 'dealer' then total else o.body_price end, 0) * coalesce(o.dep_value, 0) / 100, case when o.currency = 'JPY' then 0 else 2 end); end if;
  if total > 0 then dep := least(dep, total); end if;
  out_ := greatest(total - net, 0);
  dep_left := greatest(dep - net, 0);

  if o.status = 'open' then
    -- a deposit is asked for: a dealer after the invoice; a loan customer only once the loan is approved
    dep_open := case when o.kind = 'dealer' then o.invoiced_on is not null when o.pay_type = 'loan' then o.loan_status = 'approved' else true end;
    if o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status in ('none', 'submitted') then
      book_left := greatest(coalesce(o.booking_amount, 0) - net, 0);
      if book_left > 0 then next_what := 'booking'; next_amount := book_left; next_due := o.deposit_due; end if;
    elsif o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then null;
    elsif dep_open and dep_left > 0 then next_what := 'deposit'; next_amount := dep_left; next_due := o.deposit_due;
    elsif dep_open and out_ > 0 then next_what := 'balance'; next_amount := out_; next_due := o.balance_due;
    end if;
    if next_what is not null and next_due < today then late := today - next_due; end if;
    if dep_open and out_ > 0 and o.balance_due < today then late := greatest(late, today - o.balance_due); end if;
  end if;

  if (o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected') or (o.status = 'cancelled' and o.refundable) then refund_due := greatest(net, 0); end if;

  stage := case
    when o.status = 'completed' then 'Completed'
    when o.status = 'cancelled' then 'Cancelled'
    when o.status = 'resold' then 'Refused by dealer, resold'
    when o.kind = 'stock' then case when o.yard_on is not null then 'Company stock, in the yard' else 'Company stock, not in the yard yet' end
    when o.kind = 'dealer' and o.invoiced_on is null then 'Invoice to issue'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then 'Loan rejected'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'none' then case when book_left > 0 then 'Waiting for booking' else 'Booking received, submit the loan' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'submitted' then 'Loan submitted'
    when dep_left > 0 then case when o.kind = 'dealer' then 'Waiting for deposit' else 'Collect deposit' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.unit_agreed_on is null and o.bought_on is null then 'Agree the unit'
    when o.kind = 'customer' and o.bought_on is null then 'Deposit paid, buy the car'
    when o.arrived_on is not null and out_ > 0 then case when o.pay_type = 'loan' then 'Arrived, waiting for the bank' else 'Arrived, collect balance' end
    when o.arrived_on is not null and o.delivered_on is null then 'Arrived, to deliver'
    when o.delivered_on is not null then case when out_ > 0 then 'Delivered, money outstanding' else 'Delivered' end
    when o.vessel is not null or o.bl_no is not null then case when out_ > 0 then 'Shipped, waiting for balance' else 'Shipped' end
    when out_ > 0 then 'Waiting for balance'
    else 'Fully paid' end;

  return jsonb_build_object('total', total, 'paid', paid, 'refunded', refunded, 'net', net, 'waiting', waiting, 'waiting_n', waiting_n,
    'deposit', dep, 'deposit_left', dep_left, 'outstanding', case when o.status = 'open' then out_ else 0 end,
    'next_what', next_what, 'next_amount', next_amount, 'next_due', next_due, 'late_days', late,
    'near', next_due is not null and next_due >= today and next_due - today <= s.near_days,
    'stage', stage, 'refund_due', refund_due);
end $$;

create or replace function public.money_order_save(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; n public.money_orders; s public.money_settings; k text; changed text[] := '{}'; allowed text[];
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.status <> 'open' and exists (select 1 from jsonb_object_keys(p) x where x not in ('note', 'delivered_on')) then raise exception 'This order is closed'; end if;
  allowed := array['party_name', 'party_phone', 'party_email', 'car', 'eta', 'vessel', 'bl_no', 'bought_on', 'arrived_on', 'yard_on', 'delivered_on', 'balance_due', 'note'];
  if o.kind = 'stock' then
    allowed := array['car', 'eta', 'vessel', 'bl_no', 'bought_on', 'arrived_on', 'yard_on', 'delivered_on', 'note'];
  elsif o.kind = 'customer' then
    allowed := allowed || array['discount', 'pay_type', 'body_price', 'total_price', 'dep_mode', 'dep_value', 'booking_amount', 'deposit_due', 'loan_bank', 'loan_amount', 'loan_status', 'lou_date', 'unit_agreed_on'];
  else allowed := allowed || array['deposit_due']; end if;
  for k in select jsonb_object_keys(p) loop
    if not k = any (allowed) then raise exception 'This cannot be changed here: %', k; end if;
  end loop;
  select * into s from public.money_settings where id;
  n := jsonb_populate_record(o, (select coalesce(jsonb_object_agg(key, case when value = '""'::jsonb then 'null'::jsonb else value end), '{}') from jsonb_each(p)));
  if btrim(coalesce(n.party_name, '')) = '' or btrim(coalesce(n.car, '')) = '' then raise exception 'The name and the car cannot be empty'; end if;
  if n.dep_mode = 'percent' and n.dep_value > 100 then raise exception 'A percentage cannot be above 100'; end if;
  -- a dealer's balance is due before the ship arrives, unless staff set another date in the same save
  if n.kind = 'dealer' and (p ? 'eta') and not (p ? 'balance_due') then n.balance_due := n.eta - s.balance_before_eta; end if;
  for k in select key from jsonb_each(to_jsonb(n)) e where e.value is distinct from (to_jsonb(o) -> e.key) loop
    changed := changed || (k || ': ' || coalesce(to_jsonb(n) ->> k, '(empty)'));
  end loop;
  if cardinality(changed) = 0 then return; end if;
  update public.money_orders set party_name = n.party_name, party_phone = n.party_phone, party_email = n.party_email, car = n.car, pay_type = n.pay_type,
    body_price = n.body_price, total_price = n.total_price, dep_mode = n.dep_mode, dep_value = n.dep_value, booking_amount = n.booking_amount,
    deposit_due = n.deposit_due, balance_due = n.balance_due, eta = n.eta, vessel = n.vessel, bl_no = n.bl_no, loan_bank = n.loan_bank, loan_amount = n.loan_amount,
    loan_status = coalesce(n.loan_status, 'none'), lou_date = n.lou_date, unit_agreed_on = n.unit_agreed_on, bought_on = n.bought_on, arrived_on = n.arrived_on,
    yard_on = n.yard_on, discount = n.discount, delivered_on = n.delivered_on, note = n.note
  where id = o.id;
  perform public.money_log(o.id, 'Changed ' || array_to_string(changed, '; '));
  if o.kind = 'dealer' then
    if n.vessel is distinct from o.vessel and n.vessel is not null then perform public.money_tell_dealer(o.id, 'order_stage', 'Shipped: ' || n.car, concat_ws(' · ', n.vessel, 'ETA ' || n.eta::text)); end if;
    if n.arrived_on is distinct from o.arrived_on and n.arrived_on is not null then perform public.money_tell_dealer(o.id, 'order_stage', 'Arrived: ' || n.car, null); end if;
  end if;
end $$;

-- orders made before this update get their lines at today's amounts
do $$
declare r record;
begin
  for r in select id from public.money_orders where status in ('open', 'completed') loop perform public.comm_make(r.id); end loop;
end $$;

-- ── 10. Who may call what ──
do $$
declare f text;
begin
  foreach f in array array['comm_make(uuid)', 'comm_new_order()', 'comm_referral(uuid)', 'comm_calc(uuid)', 'money_calc(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['comm_setup_get()', 'comm_setup_save(jsonb)', 'comm_person_save(jsonb)', 'comm_order_get(uuid)', 'comm_order_save(uuid,jsonb)', 'comm_list(text)',
    'comm_approve(uuid[])', 'comm_unapprove(uuid)', 'comm_pay(uuid,uuid[],date,text)', 'comm_mine()', 'money_order_new_stock(jsonb)', 'money_stock_sell(uuid,jsonb)', 'money_order_save(uuid,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
