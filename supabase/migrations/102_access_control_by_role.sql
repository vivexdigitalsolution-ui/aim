-- Access control by role: managers, accounts, staff and Japan staff each get the screens an admin switches on, in the menu, on the address bar and in the database.
-- 1 two new roles   2 the table of who may open what (with the suggested starting set)   3 the database checks   4 the functions the admin page uses.
-- Admin always has everything. Dealers and customers are not touched by any of this.

-- 1 roles
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'staff', 'manager', 'accounts', 'ap_holder', 'customer', 'japan'));

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff', 'manager', 'accounts') and status = 'active') and public.two_step_ok()
$$;

-- 2 who may open what
create table if not exists public.role_access (
  role text not null check (role in ('manager', 'staff', 'accounts', 'japan')),
  screen text not null,
  allowed boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  primary key (role, screen)
);
create table if not exists public.role_access_default (
  role text not null, screen text not null, allowed boolean not null, primary key (role, screen)
);
create table if not exists public.role_access_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_id uuid, by_name text, role text, screen text, allowed boolean, note text
);
alter table public.role_access enable row level security;
alter table public.role_access_default enable row level security;
alter table public.role_access_log enable row level security;

insert into public.role_access_default (role, screen, allowed) values
  ('manager','home',true),
  ('staff','home',true),
  ('accounts','home',true),
  ('japan','home',false),
  ('manager','alerts',true),
  ('staff','alerts',true),
  ('accounts','alerts',true),
  ('japan','alerts',true),
  ('manager','bids',true),
  ('staff','bids',true),
  ('accounts','bids',false),
  ('japan','bids',false),
  ('manager','japan_files',true),
  ('staff','japan_files',true),
  ('accounts','japan_files',true),
  ('japan','japan_files',true),
  ('manager','orders_money',true),
  ('staff','orders_money',true),
  ('accounts','orders_money',true),
  ('japan','orders_money',false),
  ('manager','requests',true),
  ('staff','requests',true),
  ('accounts','requests',false),
  ('japan','requests',false),
  ('manager','walkin',true),
  ('staff','walkin',true),
  ('accounts','walkin',false),
  ('japan','walkin',false),
  ('manager','dealers',true),
  ('staff','dealers',true),
  ('accounts','dealers',false),
  ('japan','dealers',false),
  ('manager','membership',true),
  ('staff','membership',false),
  ('accounts','membership',false),
  ('japan','membership',false),
  ('manager','introducers',true),
  ('staff','introducers',false),
  ('accounts','introducers',false),
  ('japan','introducers',false),
  ('manager','dealer_lists',true),
  ('staff','dealer_lists',true),
  ('accounts','dealer_lists',false),
  ('japan','dealer_lists',true),
  ('manager','cars',true),
  ('staff','cars',true),
  ('accounts','cars',false),
  ('japan','cars',false),
  ('manager','calculator',true),
  ('staff','calculator',true),
  ('accounts','calculator',false),
  ('japan','calculator',false),
  ('manager','history',true),
  ('staff','history',true),
  ('accounts','history',false),
  ('japan','history',false),
  ('manager','margin',true),
  ('staff','margin',false),
  ('accounts','margin',false),
  ('japan','margin',false),
  ('manager','explorer',true),
  ('staff','explorer',true),
  ('accounts','explorer',false),
  ('japan','explorer',false),
  ('manager','offer',true),
  ('staff','offer',true),
  ('accounts','offer',false),
  ('japan','offer',false),
  ('manager','cif',true),
  ('staff','cif',false),
  ('accounts','cif',false),
  ('japan','cif',false),
  ('manager','docket',true),
  ('staff','docket',true),
  ('accounts','docket',false),
  ('japan','docket',false),
  ('manager','scrape',true),
  ('staff','scrape',false),
  ('accounts','scrape',false),
  ('japan','scrape',false),
  ('manager','costing',true),
  ('staff','costing',false),
  ('accounts','costing',true),
  ('japan','costing',false),
  ('manager','commission',true),
  ('staff','commission',false),
  ('accounts','commission',true),
  ('japan','commission',false),
  ('manager','my_commission',true),
  ('staff','my_commission',true),
  ('accounts','my_commission',false),
  ('japan','my_commission',false),
  ('manager','my_referrals',true),
  ('staff','my_referrals',true),
  ('accounts','my_referrals',false),
  ('japan','my_referrals',false),
  ('manager','japan_company',true),
  ('staff','japan_company',false),
  ('accounts','japan_company',true),
  ('japan','japan_company',false),
  ('manager','jp_cash',true),
  ('staff','jp_cash',false),
  ('accounts','jp_cash',true),
  ('japan','jp_cash',true),
  ('manager','jp_refunds',true),
  ('staff','jp_refunds',false),
  ('accounts','jp_refunds',true),
  ('japan','jp_refunds',true),
  ('manager','jp_estimate',true),
  ('staff','jp_estimate',true),
  ('accounts','jp_estimate',false),
  ('japan','jp_estimate',true),
  ('manager','jp_lists',true),
  ('staff','jp_lists',true),
  ('accounts','jp_lists',false),
  ('japan','jp_lists',true),
  ('manager','jp_rates',true),
  ('staff','jp_rates',false),
  ('accounts','jp_rates',false),
  ('japan','jp_rates',true),
  ('manager','kpi',true),
  ('staff','kpi',false),
  ('accounts','kpi',false),
  ('japan','kpi',false),
  ('manager','segments',true),
  ('staff','segments',false),
  ('accounts','segments',false),
  ('japan','segments',false),
  ('manager','market',true),
  ('staff','market',true),
  ('accounts','market',false),
  ('japan','market',false),
  ('manager','status',true),
  ('staff','status',false),
  ('accounts','status',false),
  ('japan','status',false),
  ('manager','security',true),
  ('staff','security',true),
  ('accounts','security',true),
  ('japan','security',true)
on conflict (role, screen) do update set allowed = excluded.allowed;
insert into public.role_access (role, screen, allowed) select role, screen, allowed from public.role_access_default on conflict (role, screen) do nothing;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid() and status = 'active'
$$;
drop policy if exists role_access_read on public.role_access;
create policy role_access_read on public.role_access for select to authenticated using (public.is_admin() or role = public.my_role());
drop policy if exists role_access_default_read on public.role_access_default;
create policy role_access_default_read on public.role_access_default for select to authenticated using (public.is_admin());
drop policy if exists role_access_log_read on public.role_access_log;
create policy role_access_log_read on public.role_access_log for select to authenticated using (public.is_admin());
grant select on public.role_access, public.role_access_default, public.role_access_log to authenticated;

-- 3 the database checks
-- true when the signed-in person is staff, a manager, accounts or Japan staff (not admin) and none of these screens is switched on for their role.
-- Nobody signed in (the SQL editor, the server key), admins, dealers and customers: never blocked here.
create or replace function public.area_blocked(p_keys text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null then false else coalesce((
    select p.role in ('staff', 'manager', 'accounts', 'japan') and not exists (select 1 from public.role_access r where r.role = p.role and r.screen = any (p_keys) and r.allowed)
    from public.profiles p where p.id = auth.uid()), false) end
$$;
create or replace function public.staff_in(p_keys text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() and not public.area_blocked(p_keys)
$$;

create or replace function public.is_japan_desk() returns boolean
language sql stable security definer set search_path = public as $$
  select (public.is_staff() or public.is_japan()) and not public.area_blocked(array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers'])
$$;
create or replace function public.money_need_staff() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.staff_in(array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']) then raise exception 'Staff only'; end if;
end $$;

-- a second lock on every table staff use: the existing rules still apply, and this one is added on top
do $gate$
declare t record;
begin
  for t in select * from (values
    ('ap_contacts', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('ap_device_events', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('ap_devices', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('ap_fee_defaults', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('ap_notes', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('ap_sessions', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('asnet_catalog', array['scrape','status']),
    ('bids', array['bids','japan_files','orders_money','requests','cars','margin','home','alerts','calculator','dealers']),
    ('buy_lists', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('calc_presets', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('calculator_uses', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('car_docs', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('car_files', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('car_problems', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('car_progress', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('car_shipments', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('car_task_ticks', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('catalog_index', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('cif_rates', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('cif_settings', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('cost_files', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('cost_items', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('currencies', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('currency_rates', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('custom_dockets', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('customer_passes', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('customer_picks', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_cif', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_companies', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_list_events', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_lists', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_money', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealer_terms', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('dealers', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('deep_search_units', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('deep_searches', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('docket_confirmations', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('docket_map', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('duty_rates', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('job_runs', array['scrape','status']),
    ('jp_lists', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('kpi_daily', array['kpi']),
    ('lot_catalog', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_costs', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_docket_decisions', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_features', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_history', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_paid', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lot_posters', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('lots', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('market_comps', array['market','margin','explorer','history','calculator','cars','cif','offer','segments','kpi']),
    ('market_prices', array['market','margin','explorer','history','calculator','cars','cif','offer','segments','kpi']),
    ('market_stats', array['market','margin','explorer','history','calculator','cars','cif','offer','segments','kpi']),
    ('membership_events', array['membership','dealers','orders_money']),
    ('membership_payments', array['membership','dealers','orders_money']),
    ('membership_settings', array['membership','dealers','orders_money']),
    ('membership_state', array['membership','dealers','orders_money']),
    ('money_charges', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_docs', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_events', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_orders', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_payments', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_settings', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('offer_batch_cars', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('offer_batches', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('offer_models', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('offer_picks', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('one_price_lots', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('one_price_paid', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('online_payments', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('order_costs', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('order_updates', array['japan_files','jp_cash','jp_refunds','jp_estimate','jp_lists','jp_rates','japan_company','orders_money','costing','commission','introducers']),
    ('payment_events', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('rate_card', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('recommend_picks', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('recommend_picks_one_price', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('scrape_day_skips', array['scrape','status']),
    ('scrape_targets', array['scrape','status']),
    ('scrape_venues', array['scrape','status']),
    ('scraper_brands', array['scrape','status']),
    ('scraper_grades', array['scrape','status']),
    ('scraper_model_codes', array['scrape','status']),
    ('scraper_models', array['scrape','status']),
    ('segment_models', array['market','margin','explorer','history','calculator','cars','cif','offer','segments','kpi']),
    ('segments', array['market','margin','explorer','history','calculator','cars','cif','offer','segments','kpi']),
    ('sourcing_requests', array['requests','bids','japan_files','walkin','home']),
    ('terms_acceptances', array['dealers','membership','introducers','dealer_lists','bids','japan_files','orders_money','requests','walkin','japan_company','costing','commission','my_commission','jp_cash','jp_lists','home']),
    ('watchlist', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('watchlist_one_price', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market'])
  ) v(tbl, keys) loop
    if to_regclass('public.' || t.tbl) is null then continue; end if;
    execute format('drop policy if exists access_gate on public.%I', t.tbl);
    execute format('create policy access_gate on public.%I as restrictive for all to authenticated using ((select not public.area_blocked(%L::text[]))) with check ((select not public.area_blocked(%L::text[])))', t.tbl, t.keys, t.keys);
  end loop;
end $gate$;

-- people: staff names are readable by every staff role (every screen shows who did what), but only those who may handle dealers can change a dealer's account
drop policy if exists access_gate_upd on public.profiles;
create policy access_gate_upd on public.profiles as restrictive for update to authenticated
  using (id = auth.uid() or (select not public.area_blocked(array['dealers','dealer_lists','jp_lists','introducers','membership']::text[]))) with check (id = auth.uid() or (select not public.area_blocked(array['dealers','dealer_lists','jp_lists','introducers','membership']::text[])));
drop policy if exists access_gate_del on public.profiles;
create policy access_gate_del on public.profiles as restrictive for delete to authenticated using ((select not public.area_blocked(array['dealers','dealer_lists','jp_lists','introducers']::text[])));

-- the functions that skip the table rules are changed from their live text: where they ask is_staff() they now also ask for the screens
do $fn$
declare r record; d text; n text;
begin
  for r in select * from (values
    ('ap_lot_breakdown', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('ap_lot_costs', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('bids_deal_guard', array['bids','japan_files','orders_money','requests','cars','margin','home','alerts','calculator','dealers']),
    ('calculator_use', array['calculator']),
    ('car_duty_reference', array['cif','calculator','jp_estimate','jp_rates','japan_files','margin','orders_money','costing','bids','cars','offer','explorer','requests']),
    ('car_file_from_bid', array['bids','japan_files']),
    ('car_flags', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('comm_mine', array['my_commission','commission']),
    ('customer_cars', array['walkin']),
    ('dealer_cif_set', array['dealers','dealer_lists','jp_lists','introducers']),
    ('dealer_company_remove', array['dealers','dealer_lists','jp_lists','introducers']),
    ('dealer_company_save', array['dealers','dealer_lists','jp_lists','introducers']),
    ('dealer_remove', array['dealers','dealer_lists','jp_lists','introducers']),
    ('dealer_save', array['dealers','dealer_lists','jp_lists','introducers']),
    ('dealer_won_price_set', array['dealers','dealer_lists','jp_lists','introducers']),
    ('jp_link_dealer', array['dealers','dealer_lists','jp_lists','introducers']),
    ('lite_card_prices', array['cars','calculator','history','margin','explorer','offer','docket','bids','requests','japan_files','scrape','cif','home','walkin','dealer_lists','segments','market']),
    ('membership_give', array['membership','dealers','orders_money']),
    ('membership_renewals', array['membership','dealers','orders_money']),
    ('money_can_read', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_can_upload', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_inv_view', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('money_reminders', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('online_mark_done', array['orders_money','costing','commission','my_commission','my_referrals','japan_company','japan_files','jp_cash','jp_refunds','introducers','membership']),
    ('recommended_bid_in', array['bids','japan_files','orders_money','requests','cars','margin','home','alerts','calculator','dealers']),
    ('sourcing_notify', array['requests','bids','japan_files','walkin','home']),
    ('sourcing_touch', array['requests','bids','japan_files','walkin','home']),
    ('staff_set_bid', array['bids','japan_files','orders_money','requests','cars','margin','home','alerts','calculator','dealers'])
  ) v(fn, keys) loop
    for d in select pg_get_functiondef(p.oid) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn loop
      n := regexp_replace(d, '(public\.)?is_staff\(\)', 'public.staff_in(array[' || (select string_agg(quote_literal(k), ',') from unnest(r.keys) k) || '])', 'g');
      if n <> d then execute n; end if;
    end loop;
  end loop;
  -- the staff lists and the role guards know the two new roles
  for r in select * from (values ('profiles_role_guard'), ('profiles_guard'), ('staff_two_step_list')) v(fn) loop
    for d in select pg_get_functiondef(p.oid) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn loop
      n := replace(replace(replace(d, '(''admin'', ''staff'', ''japan'')', '(''admin'', ''staff'', ''japan'', ''manager'', ''accounts'')'), '(''staff'', ''japan'', ''admin'')', '(''staff'', ''japan'', ''admin'', ''manager'', ''accounts'')'), 'role in (''staff'', ''manager'', ''accounts'', ''japan'')', 'role in (''staff'', ''manager'', ''accounts'', ''japan'')');
      if n <> d then execute n; end if;
    end loop;
  end loop;
end $fn$;

-- 4 what the screens use
create or replace function public.my_access() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  select role into r from public.profiles where id = auth.uid() and status = 'active';
  if r is null then return jsonb_build_object('role', null, 'all', false, 'screens', '[]'::jsonb); end if;
  if r = 'admin' then return jsonb_build_object('role', r, 'all', true, 'screens', '[]'::jsonb); end if;
  return jsonb_build_object('role', r, 'all', false, 'screens', coalesce((select jsonb_agg(screen order by screen) from public.role_access where role = r and allowed), '[]'::jsonb));
end $$;

create or replace function public.access_save(p_role text, p_screen text, p_allowed boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
declare me public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can change access' using errcode = '42501'; end if;
  if p_role not in ('manager', 'staff', 'accounts', 'japan') then raise exception 'Unknown role'; end if;
  if p_screen in ('staff', 'access', 'jp_boss', 'jp_commission') then raise exception 'That screen is for admin only'; end if;
  if not exists (select 1 from public.role_access_default where role = p_role and screen = p_screen) then raise exception 'Unknown screen'; end if;
  select * into me from public.profiles where id = auth.uid();
  insert into public.role_access (role, screen, allowed, updated_by) values (p_role, p_screen, p_allowed, auth.uid())
    on conflict (role, screen) do update set allowed = excluded.allowed, updated_at = now(), updated_by = auth.uid()
    where public.role_access.allowed is distinct from excluded.allowed;
  insert into public.role_access_log (by_id, by_name, role, screen, allowed) values (auth.uid(), coalesce(nullif(btrim(me.contact_name), ''), me.email), p_role, p_screen, p_allowed);
end $$;

create or replace function public.access_reset(p_role text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare me public.profiles;
begin
  if not public.is_admin() then raise exception 'Only an admin can change access' using errcode = '42501'; end if;
  if p_role not in ('manager', 'staff', 'accounts', 'japan') then raise exception 'Unknown role'; end if;
  select * into me from public.profiles where id = auth.uid();
  update public.role_access r set allowed = d.allowed, updated_at = now(), updated_by = auth.uid() from public.role_access_default d where d.role = r.role and d.screen = r.screen and r.role = p_role;
  insert into public.role_access_log (by_id, by_name, role, screen, allowed, note) values (auth.uid(), coalesce(nullif(btrim(me.contact_name), ''), me.email), p_role, null, null, 'reset to the suggested set');
end $$;
revoke all on function public.access_save(text, text, boolean), public.access_reset(text) from public, anon;
grant execute on function public.my_access() to authenticated;
grant execute on function public.access_save(text, text, boolean), public.access_reset(text) to authenticated;

-- A last look
select (select count(*) from public.role_access) as rules,
       (select count(*) from pg_policies where schemaname = 'public' and policyname = 'access_gate') as gated_tables,
       (select prosrc like '%area_blocked%' from pg_proc where proname = 'is_japan_desk') as japan_desk_gated,
       (select count(*) from pg_constraint where conname = 'profiles_role_check') = 1 as roles_ok;
