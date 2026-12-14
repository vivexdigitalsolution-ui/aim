-- 149: distributor and marketing people see the dealer screens with the real live cars, to show a customer.
-- They may READ cars, prices and market data, the same as a dealer on the Partner plan. They may NOT write anything about cars:
-- practice bids, buys, watchlist and lists are kept on their own device by the app.
-- Safe to run more than once.

create or replace function public.is_demo_viewer() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('distributor', 'marketing') and status = 'active') and public.session_ok()
$$;
revoke all on function public.is_demo_viewer() from public, anon;
grant execute on function public.is_demo_viewer() to authenticated;

-- ── reading the cars and the market data ──
drop policy if exists lots_demo on public.lots;
create policy lots_demo on public.lots for select to authenticated using (my_eligible and (select public.is_demo_viewer()));

drop policy if exists one_price_demo on public.one_price_lots;
create policy one_price_demo on public.one_price_lots for select to authenticated using (
  (select public.is_demo_viewer())
  and (deadline > now() or (source = 'asnet' and deadline is null))
  and mfg_year is not null
  and mfg_year >= extract(year from now())::integer - coalesce((select max_car_age_years from public.app_settings where id), 5));

do $$
declare t text;
begin
  foreach t in array array['lot_history', 'lot_features', 'lot_paid', 'one_price_paid', 'market_stats', 'market_comps', 'lot_catalog', 'catalog_index', 'cif_rates', 'cif_settings'] loop
    execute format('drop policy if exists demo_read on public.%I', t);
    execute format('create policy demo_read on public.%I for select to authenticated using ((select public.is_demo_viewer()))', t);
  end loop;
  -- ── nothing about cars may be written by these accounts, whatever the app sends ──
  foreach t in array array['watchlist', 'watchlist_one_price', 'saved_preferences', 'preferences', 'buy_lists'] loop
    execute format('drop policy if exists demo_no_insert on public.%I', t);
    execute format('drop policy if exists demo_no_update on public.%I', t);
    execute format('drop policy if exists demo_no_delete on public.%I', t);
    execute format('create policy demo_no_insert on public.%I as restrictive for insert to authenticated with check (not (select public.is_demo_viewer()))', t);
    execute format('create policy demo_no_update on public.%I as restrictive for update to authenticated using (not (select public.is_demo_viewer()))', t);
    execute format('create policy demo_no_delete on public.%I as restrictive for delete to authenticated using (not (select public.is_demo_viewer()))', t);
  end loop;
end $$;

-- ── the functions behind the dealer screens ──
-- Each one is changed from the version that is live today: one condition is widened, everything else stays as it is.
-- If a line is not found the whole file stops, so nothing is half changed.
do $$
declare r record; def text;
begin
  for r in select * from (values
    ('ap_jpy_rate',        $a$public.has_feature('margin_tools')$a$, $b$(public.has_feature('margin_tools') or public.is_demo_viewer())$b$),
    ('ap_lot_costs',       $a$public.has_feature('margin_tools')$a$, $b$(public.has_feature('margin_tools') or public.is_demo_viewer())$b$),
    ('ap_lot_breakdown',   $a$p.role = 'ap_holder' and p.status = 'active'))$a$, $b$p.role = 'ap_holder' and p.status = 'active') or public.is_demo_viewer())$b$),
    ('recommended_bid_in', $a$p.role = 'ap_holder' and p.status = 'active'))$a$, $b$p.role = 'ap_holder' and p.status = 'active') or public.is_demo_viewer())$b$),
    ('car_flags',          $a$public.is_active_ap()$a$, $b$(public.is_active_ap() or public.is_demo_viewer())$b$),
    ('car_duty_reference', $a$public.is_active_ap()$a$, $b$(public.is_active_ap() or public.is_demo_viewer())$b$),
    ('lite_jpy_rate',      $a$public.is_active_ap()$a$, $b$(public.is_active_ap() or public.is_demo_viewer())$b$),
    ('stock_viewer',       $a$role in ('ap_holder', 'admin', 'manager', 'staff')$a$, $b$role in ('ap_holder', 'admin', 'manager', 'staff', 'distributor', 'marketing')$b$),
    ('my_fee_table',       $a$me.role not in ('ap_holder', 'staff', 'admin')$a$, $b$me.role not in ('ap_holder', 'staff', 'admin', 'distributor', 'marketing')$b$),
    ('calculator_status',  $a$p.role in ('admin', 'staff') then$a$, $b$p.role in ('admin', 'staff', 'distributor', 'marketing') then$b$),
    -- their calculations are not recorded
    ('calculator_use',     $a$if not public.staff_in(array['calculator']) then$a$, $b$if not (public.staff_in(array['calculator']) or public.is_demo_viewer()) then$b$)
  ) as v(fn, old, new) loop
    select pg_get_functiondef(p.oid) into strict def from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = r.fn;
    continue when position(r.new in def) > 0;      -- already done
    if position(r.old in def) = 0 then raise exception '149: the expected line is not in %', r.fn; end if;
    execute replace(def, r.old, r.new);
  end loop;
end $$;

notify pgrst, 'reload schema';
