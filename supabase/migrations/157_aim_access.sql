-- AIM access control: the admin switches screens off and on for marketing, distributor, dealer (AP holder) and walk-in accounts
-- (hub > Access control > AIM). Everything starts ON, so running this changes nothing until a switch is turned off.
-- The menus and addresses are handled by the app; this file adds the list and the database locks. Staff are never affected.
-- NOTE for later updates: my_bids, my_cars, my_money, money_slip_submit, intro_me, intro_apply, comm_mine, partner_me, partner_team_set,
-- customer_cars, customer_car, ready_stock_list and ready_stock_get now check the switch and then call <name>__open, which holds the real work.
-- A later change to one of them belongs in <name>__open.

-- 1 the list
create table if not exists public.aim_access (
  role text not null check (role in ('marketing', 'distributor', 'ap_holder', 'customer')),
  screen text not null,
  allowed boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  primary key (role, screen)
);
create table if not exists public.aim_access_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_id uuid, by_name text, role text, screen text, allowed boolean, note text
);
insert into public.aim_access (role, screen)
select r, s.screen from (values
  ('alerts', array['marketing','distributor','ap_holder']),
  ('cars', array['marketing','distributor','ap_holder']),
  ('for_you', array['customer']),
  ('ready_stock', array['marketing','distributor','ap_holder']),
  ('watchlist', array['marketing','distributor','ap_holder']),
  ('today', array['marketing','distributor','ap_holder']),
  ('margin', array['marketing','distributor','ap_holder']),
  ('explorer', array['marketing','distributor','ap_holder']),
  ('history', array['marketing','distributor','ap_holder']),
  ('calculator', array['marketing','distributor','ap_holder']),
  ('buylist', array['marketing','distributor','ap_holder']),
  ('preferences', array['marketing','distributor','ap_holder']),
  ('requests', array['marketing','distributor','ap_holder']),
  ('orders', array['marketing','distributor','ap_holder']),
  ('payments', array['ap_holder']),
  ('plans', array['ap_holder']),
  ('membership', array['ap_holder']),
  ('referrals', array['ap_holder','customer']),
  ('invite', array['marketing','distributor']),
  ('earnings', array['marketing','distributor']),
  ('network', array['distributor']),
  ('team', array['distributor'])
) s(screen, roles) cross join unnest(s.roles) r
on conflict (role, screen) do nothing;

alter table public.aim_access enable row level security;
alter table public.aim_access_log enable row level security;
drop policy if exists aim_access_read on public.aim_access;
create policy aim_access_read on public.aim_access for select to authenticated using (public.is_admin());
drop policy if exists aim_access_log_read on public.aim_access_log;
create policy aim_access_log_read on public.aim_access_log for select to authenticated using (public.is_admin());
revoke all on public.aim_access, public.aim_access_log from anon, authenticated;
grant select on public.aim_access, public.aim_access_log to authenticated;
grant select, insert, update, delete on public.aim_access, public.aim_access_log to service_role;

-- 2 is this screen switched off for the person asking?
create or replace function public.aim_closed(p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles p join public.aim_access a on a.role = p.role
    where p.id = auth.uid() and a.screen = p_key and not a.allowed
      -- a suspended Partner dealer always keeps their payments, so they can still pay
      and not (p_key = 'payments' and p.role = 'ap_holder' and p.status = 'suspended' and p.app_version = 'partner' and coalesce(p.suspended_reason, '') !~ '^Too many devices'))
$$;
create or replace function public.aim_need(p_key text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if public.aim_closed(p_key) then raise exception 'This screen is switched off for your account.'; end if;
end $$;
/** The screens the signed-in person may not open. */
create or replace function public.aim_my_closed() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(a.screen order by a.screen) filter (where public.aim_closed(a.screen)), '{}')
  from public.profiles p join public.aim_access a on a.role = p.role where p.id = auth.uid()
$$;

-- 3 the admin's switches
create or replace function public.aim_access_save(p_role text, p_screen text, p_allowed boolean) returns void
language plpgsql security definer set search_path = public as $$
declare me public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can change access'; end if;
  if not exists (select 1 from public.aim_access where role = p_role and screen = p_screen) then raise exception 'Unknown screen'; end if;
  select * into me from public.profiles where id = auth.uid();
  update public.aim_access set allowed = p_allowed, updated_at = now(), updated_by = auth.uid() where role = p_role and screen = p_screen and allowed is distinct from p_allowed;
  if found then
    insert into public.aim_access_log (by_id, by_name, role, screen, allowed) values (auth.uid(), coalesce(nullif(btrim(me.contact_name), ''), me.email), p_role, p_screen, p_allowed);
  end if;
end $$;
create or replace function public.aim_access_reset(p_role text) returns void
language plpgsql security definer set search_path = public as $$
declare me public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can change access'; end if;
  select * into me from public.profiles where id = auth.uid();
  update public.aim_access set allowed = true, updated_at = now(), updated_by = auth.uid() where role = p_role and not allowed;
  if found then
    insert into public.aim_access_log (by_id, by_name, role, screen, allowed, note) values (auth.uid(), coalesce(nullif(btrim(me.contact_name), ''), me.email), p_role, null, null, 'every screen turned on');
  end if;
end $$;
revoke all on function public.aim_closed(text), public.aim_need(text), public.aim_my_closed(), public.aim_access_save(text, text, boolean), public.aim_access_reset(text) from public, anon;
grant execute on function public.aim_closed(text), public.aim_need(text), public.aim_my_closed(), public.aim_access_save(text, text, boolean), public.aim_access_reset(text) to authenticated, service_role;

-- 4 the locks on the person's own records (added on top of the existing rules)
do $lock$
declare t record;
begin
  for t in select * from (values ('watchlist', 'watchlist'), ('watchlist_one_price', 'watchlist'), ('saved_preferences', 'preferences'),
                                 ('sourcing_requests', 'requests'), ('buy_lists', 'buylist')) v(tbl, key) loop
    execute format('drop policy if exists aim_screen_lock on public.%I', t.tbl);
    execute format('create policy aim_screen_lock on public.%I as restrictive for all to authenticated using (not (select public.aim_closed(%L))) with check (not (select public.aim_closed(%L)))', t.tbl, t.key, t.key);
  end loop;
end $lock$;
-- alerts: reading only, so that the system can still write them
drop policy if exists aim_screen_lock on public.notifications;
create policy aim_screen_lock on public.notifications as restrictive for select to authenticated using (not (select public.aim_closed('alerts')));

-- My bid orders off = no bidding and no buy requests either
create or replace function public.aim_orders_lock() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.aim_need('orders');
  return new;
end $$;
drop trigger if exists aim_orders_lock on public.bids;
create trigger aim_orders_lock before insert or update on public.bids for each row execute function public.aim_orders_lock();
drop trigger if exists aim_orders_lock on public.one_price_buys;
create trigger aim_orders_lock before insert on public.one_price_buys for each row execute function public.aim_orders_lock();
drop trigger if exists aim_orders_lock on public.stock_requests;
create trigger aim_orders_lock before insert on public.stock_requests for each row execute function public.aim_orders_lock();

-- 5 the functions behind the screens: keep the real one as <name>__open and put the check in front
do $wrap$
declare f record; cur regprocedure; kept regprocedure;
begin
  for f in select * from (values
    ('my_bids', ''), ('my_cars', ''), ('my_money', ''), ('money_slip_submit', 'uuid, numeric, date, text, numeric'),
    ('intro_me', ''), ('intro_apply', 'jsonb'), ('comm_mine', ''), ('partner_me', ''), ('partner_team_set', 'uuid, boolean'),
    ('customer_cars', 'jsonb'), ('customer_car', 'uuid'), ('ready_stock_list', ''), ('ready_stock_get', 'uuid')) v(name, args) loop
    cur := to_regprocedure(format('public.%I(%s)', f.name, f.args));
    -- already our check in front: nothing to move (this file can be run again)
    if cur is not null and (select prosrc from pg_proc where oid = cur) not like '%aim-lock%' then
      kept := to_regprocedure(format('public.%I(%s)', f.name || '__open', f.args));
      if kept is not null then execute format('drop function public.%I(%s)', f.name || '__open', f.args); end if;
      execute format('alter function public.%I(%s) rename to %I', f.name, f.args, f.name || '__open');
      execute format('revoke all on function public.%I(%s) from public, anon, authenticated', f.name || '__open', f.args);
    end if;
  end loop;
end $wrap$;

create or replace function public.my_bids() returns setof jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock: empty, not an error
  if public.aim_closed('orders') then return; end if;
  return query select x from public.my_bids__open() x;
end $$;
create or replace function public.my_cars() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('orders');
  return public.my_cars__open();
end $$;
create or replace function public.my_money() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('payments');
  return public.my_money__open();
end $$;
create or replace function public.money_slip_submit(p_order uuid, p_amount numeric, p_paid_on date, p_path text, p_sent_myr numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('payments');
  return public.money_slip_submit__open(p_order, p_amount, p_paid_on, p_path, p_sent_myr);
end $$;
create or replace function public.intro_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('referrals');
  return public.intro_me__open();
end $$;
create or replace function public.intro_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('referrals');
  perform public.intro_apply__open(p);
end $$;
create or replace function public.comm_mine() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock (marketing and distributors have no My referrals screen, so partner_me is not affected)
  perform public.aim_need('referrals');
  return public.comm_mine__open();
end $$;
-- one answer feeds four screens: take out the parts of the ones that are off
create or replace function public.partner_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare j jsonb;
begin  -- aim-lock
  j := public.partner_me__open();
  if public.aim_closed('invite') then j := j || jsonb_build_object('code', null); end if;
  if public.aim_closed('earnings') then j := j || jsonb_build_object('earnings', jsonb_build_object('lines', '[]'::jsonb), 'fee', null); end if;
  if public.aim_closed('team') then j := j || jsonb_build_object('team', null); end if;
  -- My network off: their own dealers stay (shown with the invite links), the team's dealers go
  if public.aim_closed('network') then
    j := j || jsonb_build_object('dealers', coalesce((select jsonb_agg(d) from jsonb_array_elements(j -> 'dealers') d where (d ->> 'mine')::boolean), '[]'::jsonb));
  end if;
  return j;
end $$;
create or replace function public.partner_team_set(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('team');
  perform public.partner_team_set__open(p_id, p_active);
end $$;
create or replace function public.customer_cars(p_filters jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('for_you');
  return public.customer_cars__open(p_filters);
end $$;
create or replace function public.customer_car(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('for_you');
  return public.customer_car__open(p_id);
end $$;
create or replace function public.ready_stock_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('ready_stock');
  return public.ready_stock_list__open();
end $$;
create or replace function public.ready_stock_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin  -- aim-lock
  perform public.aim_need('ready_stock');
  return public.ready_stock_get__open(p_id);
end $$;

revoke all on function public.my_bids(), public.my_cars(), public.my_money(), public.money_slip_submit(uuid, numeric, date, text, numeric), public.intro_me(), public.intro_apply(jsonb),
  public.comm_mine(), public.partner_me(), public.partner_team_set(uuid, boolean), public.ready_stock_list(), public.ready_stock_get(uuid) from public, anon;
grant execute on function public.my_bids(), public.my_cars(), public.my_money(), public.money_slip_submit(uuid, numeric, date, text, numeric), public.intro_me(), public.intro_apply(jsonb),
  public.comm_mine(), public.partner_me(), public.partner_team_set(uuid, boolean), public.ready_stock_list(), public.ready_stock_get(uuid) to authenticated, service_role;
revoke all on function public.customer_cars(jsonb), public.customer_car(uuid) from public;
grant execute on function public.customer_cars(jsonb), public.customer_car(uuid) to anon, authenticated, service_role;

notify pgrst, 'reload schema';

select (select count(*) from public.aim_access) as switches, (select count(*) from public.aim_access where not allowed) as switched_off,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname like '%\_\_open') as functions_kept;
