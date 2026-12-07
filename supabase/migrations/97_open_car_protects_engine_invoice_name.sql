-- 97: a car of ours protects a dealer from suspension; engine number and invoice name on the car file.
--
--   * A dealer who has a won car (or a hand-typed car still being bid) that is not closed is not suspended for "no order", for a no-car renewal,
--     or because a trial ended. Looked at again at each check (every 5 minutes and in the daily job) until the car is closed.
--     Too many devices still suspends. A dealer already suspended stays so: staff reactivate.
--   * Car file: engine number and invoice name. The engine number prints on the invoice (and can be typed over there); the invoice name is the
--     buyer name on the printed invoice when it differs from the dealer's company. Invoices already issued keep what they print until saved again.
--
-- Run after 96, in the Japan Auction project > SQL Editor. Safe to run twice.

alter table public.car_files add column if not exists engine_no    text;
alter table public.car_files add column if not exists invoice_name text;

create or replace function public.has_open_car(p_ap uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.car_files f where f.ap_id = p_ap and f.closed_at is null and (f.result = 'won' or (f.bid_id is null and f.result = 'bidding'))) $$;
revoke all on function public.has_open_car(uuid) from public, anon, authenticated;

-- as in 88, plus the open car
create or replace function public.membership_enforce(p_ap uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r record; d public.profiles; st public.membership_state; v public.version_settings; q jsonb; v_why text; v_was text; n int := 0;
begin
  for r in select p.id from public.profiles p left join public.membership_state m on m.ap_id = p.id
            where p.role = 'ap_holder' and p.expires_at <= now() and (m.judged_to is null or m.judged_to < p.expires_at) and (p_ap is null or p.id = p_ap) loop
    perform pg_advisory_xact_lock(hashtext('membership:' || r.id::text));
    select * into d from public.profiles where id = r.id for update;
    select * into st from public.membership_state where ap_id = r.id;
    continue when d.expires_at is null or d.expires_at > now() or coalesce(st.judged_to >= d.expires_at, false);
    -- a payment on its way: wait for it
    continue when exists (select 1 from public.online_payments o where o.ap_id = r.id and (o.status = 'review' or (o.status = 'pending' and o.created_at > now() - interval '30 minutes')));
    v_why := null;
    if d.status = 'active' then
      if st.source = 'trial' and not exists (select 1 from public.membership_payments x where x.ap_id = r.id and x.cancelled_at is null) then
        select * into v from public.version_settings where version = coalesce(st.trial_version, 'aim');
        if v.trial_end = 'suspend' and d.app_version = v.version then v_why := 'Free trial ended with no subscription'; end if;
      elsif st.source = 'paid' then
        q := public.membership_renewal(r.id);
        if (q ->> 'needs_car')::boolean and not (q ->> 'can_renew')::boolean and q ->> 'no_car_action' = 'suspend' then
          -- a bid for an auction inside the period still has no result: wait up to 2 days for staff to mark it. Only a won bid counts.
          continue when now() < d.expires_at + interval '2 days' and exists (
            select 1 from public.bids b join public.lots l on l.id = b.lot_id
             where b.ap_id = r.id and b.status in ('pending', 'placed')
               and l.auction_date between ((q ->> 'period_from')::timestamptz at time zone 'Asia/Kuala_Lumpur')::date
                                      and ((q ->> 'period_to')::timestamptz at time zone 'Asia/Kuala_Lumpur')::date);
          v_why := 'No car bought in the period ' || public.membership_day((q ->> 'period_from')::timestamptz) || ' to ' || public.membership_day((q ->> 'period_to')::timestamptz);
        end if;
      end if;
    end if;
    -- a dealer with a car of ours in hand is not suspended: looked at again at the next check, until the car is closed
    if v_why is not null and public.has_open_car(r.id) then continue; end if;
    insert into public.membership_state as m (ap_id, judged_to) values (r.id, d.expires_at) on conflict (ap_id) do update set judged_to = excluded.judged_to;
    if v_why is not null then
      v_was := coalesce(current_setting('auction.system', true), '');
      perform set_config('auction.system', 'on', true);
      update public.profiles set status = 'suspended', suspended_at = now(), suspended_reason = v_why where id = r.id;
      perform set_config('auction.system', v_was, true);
      insert into public.membership_events (ap_id, actor_name, event, detail) values (r.id, 'System', 'suspended', v_why);
      perform public.notify_staff('membership', 'Dealer suspended: ' || coalesce(d.company_name, d.contact_name, d.email, 'a dealer'), v_why, '/aps', null);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.membership_enforce(uuid) from public, anon, authenticated;
grant execute on function public.membership_enforce(uuid) to service_role;

-- as in 88, plus the open car
create or replace function public.housekeeping() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.app_settings; jst_today date := (now() at time zone 'Asia/Tokyo')::date; n_lots int; n_hist int; n_susp int; n_cancel int; n_runs int; n_ended int;
begin
  if auth.uid() is not null and not public.is_staff() then raise exception 'Staff only'; end if;
  select * into s from public.app_settings where id;

  n_ended := public.membership_enforce(null);        -- trials and paid periods that ran out

  delete from public.bids b using public.lots l
    where b.lot_id = l.id and l.auction_date < jst_today and b.status = 'cancelled'
      and not exists (select 1 from public.bids o where o.lot_id = l.id and o.status <> 'cancelled');
  get diagnostics n_cancel = row_count;

  delete from public.lots l where l.auction_date < jst_today and not exists (select 1 from public.bids b where b.lot_id = l.id);
  get diagnostics n_lots = row_count;

  delete from public.lot_history where auction_date < jst_today - (s.history_weeks * 7 + 7);
  get diagnostics n_hist = row_count;

  delete from public.scrape_runs where started_at < now() - interval '14 days';
  get diagnostics n_runs = row_count;

  update public.profiles p set status = 'suspended', suspended_at = now(),
         suspended_reason = 'No order for ' || coalesce(v.inactive_days, s.inactive_suspend_days) || ' days'
    from public.version_settings v
   where v.version = p.app_version and p.role = 'ap_holder' and p.status = 'active'
     and coalesce(p.last_order_at, p.activated_at, p.created_at) < now() - make_interval(days => coalesce(v.inactive_days, s.inactive_suspend_days))
     and not public.has_open_car(p.id)
     and not exists (select 1 from public.membership_state ms
                      where ms.ap_id = p.id and ms.source = 'paid' and public.effective_tier(p.tier, p.expires_at) <> 'free');
  get diagnostics n_susp = row_count;

  return jsonb_build_object('lots_deleted', n_lots, 'cancelled_bids_cleared', n_cancel, 'history_deleted', n_hist, 'run_logs_deleted', n_runs, 'ap_suspended', n_susp, 'memberships_ended', n_ended);
end $$;

-- as in 82, plus the engine number from the car file
create or replace function public.money_inv_car(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; l public.lots; cf public.car_files; d jsonb; s jsonb; fam text; trim_ text;
begin
  select * into o from public.money_orders where id = p_order;
  select * into l from public.lots where id = o.lot_id;
  select * into cf from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1;
  select data into s from public.invoice_setup where id;
  fam := coalesce(nullif(btrim(l.model_family), ''), split_part(coalesce(l.model, ''), ' ', 1));
  trim_ := case when upper(coalesce(l.model, '')) like upper(fam) || '%' then btrim(substr(l.model, length(fam) + 1)) else coalesce(l.model, '') end;
  d := jsonb_build_object(
    'make', upper(coalesce(l.brand, '')), 'model', upper(coalesce(fam, '')),
    'grade', upper(concat_ws(' ', nullif(trim_, ''), case when l.drive = '4WD' then '4WD' end)),
    'first_reg', upper(concat_ws(' ', to_char(make_date(2000, nullif(l.first_reg_month, 0), 1), 'Mon'), l.mfg_year::text)),
    'chassis', upper(coalesce(l.chassis_no, '')), 'engine_no', upper(btrim(coalesce(cf.engine_no, ''))), 'model_code', upper(coalesce(l.model_code, '')),
    'engine_cc', coalesce(l.engine_cc::text, ''), 'fuel', upper(coalesce(l.fuel, '')),
    'color', upper(coalesce(l.color, '')), 'color_code', '',
    'mileage_km', coalesce(l.mileage_km::text, ''), 'seats', coalesce(l.seats::text, ''),
    'loading_port', coalesce(s -> 'loading_ports' ->> 0, ''), 'discharge_port', coalesce(s -> 'discharge_ports' ->> 0, ''),
    'ship_term', coalesce(s ->> 'ship_term', 'CIF'));
  return d || o.inv;
end $$;

-- as in 93, plus the invoice name from the car file
create or replace function public.money_inv_buyer(p_order uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('company', coalesce((select nullif(btrim(c.invoice_name), '') from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1), nullif(btrim(p.company_name), ''), o.party_name), 'address', coalesce(p.address, ''),
    'reg_no', coalesce(p.company_reg_no, ''), 'attn', coalesce(p.contact_name, ''), 'email', coalesce(p.email, ''),
    'tel', coalesce(nullif(btrim(p.phone), ''), p.whatsapp, o.party_phone, ''))
  from public.money_orders o left join public.profiles p on p.id = o.ap_id where o.id = p_order $$;

-- as in 82, plus the engine number
create or replace function public.money_inv_save(p_id uuid, p jsonb, p_latest_seller boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; d jsonb; k text;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has this invoice'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if o.invoiced_on is not null and not public.is_admin() then raise exception 'The invoice is issued: only an admin can change it'; end if;
  d := o.inv;
  foreach k in array array['make', 'model', 'grade', 'first_reg', 'chassis', 'engine_no', 'model_code', 'engine_cc', 'fuel', 'color', 'color_code', 'mileage_km', 'seats', 'loading_port', 'discharge_port', 'ship_term'] loop
    if p ? k then d := d || jsonb_build_object(k, upper(btrim(coalesce(p ->> k, '')))); end if;
  end loop;
  update public.money_orders set inv = d where id = o.id;
  if o.invoiced_on is not null then
    if o.invoice_no is null then update public.money_orders set invoice_no = public.money_inv_number(o.invoiced_on, true) where id = o.id; end if;
    perform public.money_inv_freeze(o.id, p_latest_seller);
    select * into o from public.money_orders where id = p_id;
    perform public.money_log(o.id, 'Invoice ' || o.invoice_no || ' details saved');
    perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || o.invoice_no || ' updated', o.car);
  else
    perform public.money_log(o.id, 'Invoice details saved');
  end if;
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select exists (select 1 from information_schema.columns where table_name = 'car_files' and column_name = 'engine_no')
   and exists (select 1 from information_schema.columns where table_name = 'car_files' and column_name = 'invoice_name') as new_columns,
       not has_function_privilege('authenticated', 'public.has_open_car(uuid)', 'execute') as helper_locked,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('membership_enforce', 'housekeeping') and prosrc like '%has_open_car%') = 2 as suspension_protected,
       (select prosrc like '%engine_no%' from pg_proc where proname = 'money_inv_car' and pronamespace = 'public'::regnamespace)
   and (select prosrc like '%invoice_name%' from pg_proc where proname = 'money_inv_buyer' and pronamespace = 'public'::regnamespace)
   and (select prosrc like '%engine_no%' from pg_proc where proname = 'money_inv_save' and pronamespace = 'public'::regnamespace) as invoice_ready;
