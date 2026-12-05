-- 93: Japan car files: costs, refunds to track, margin, export rates, invoices for hand-typed orders, and a "Japan staff" sign-in.
--
--   * The cost lines are the same ones Order costing already uses. A line now also belongs to the car file.
--   * A refundable amount is not a cost while it is expected back. Mark it "will not return" and it counts against the margin.
--   * The car file holds what the dealer is charged on top: CIF and shipping, inland transport, our body mark-up (only when switched on), discount.
--     On a file made from a bid, CIF and discount are the bid's own fields and stay in step with it.
--   * Hand-typed orders can now be invoiced from the file.
--   * New role "japan": the Japan screens and the margin, nothing else. Two-step sign-in applies to it like to staff.
--
-- Run after 92, in the Japan Auction project > SQL Editor. Safe to run twice.

-- ── 1. the Japan staff role ──
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'staff', 'ap_holder', 'customer', 'japan'));

create or replace function public.is_japan() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'japan' and status = 'active') and public.two_step_ok()
$$;
create or replace function public.is_japan_desk() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_staff() or public.is_japan()
$$;
grant execute on function public.is_japan(), public.is_japan_desk() to anon, authenticated, service_role;

-- as in 86, and a Japan account is a staff account: only an admin changes it
create or replace function public.profiles_role_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- no user: the SQL editor and the server key. 'auction.system': the database's own functions (e.g. turning a new account into a walk-in customer)
  if auth.uid() is null or coalesce(current_setting('auction.system', true), '') = 'on' or public.is_admin() then return new; end if;
  if new.id is distinct from old.id then raise exception 'An account cannot be moved'; end if;
  if new.role is distinct from old.role then raise exception 'Only an admin can change a role'; end if;
  if old.role in ('admin', 'staff', 'japan') and old.id <> auth.uid() then raise exception 'Only an admin can change a staff or admin account'; end if;
  return new;
end $$;

-- two-step sign-in covers the new role (the four functions as in 90)
create or replace function public.two_step_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'required', coalesce((select staff_two_step from public.app_settings where id), false) and exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff', 'japan')),
    'passed', coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2',
    'enrolled', exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status::text = 'verified'))
$$;

create or replace function public.staff_two_step_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'on', coalesce((select staff_two_step from public.app_settings where id), false),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email), 'email', p.email, 'role', p.role, 'status', p.status,
          'enrolled', exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status::text = 'verified')) order by p.role, p.email)
        from public.profiles p where p.role in ('admin', 'staff', 'japan')), '[]'::jsonb));
end $$;

create or replace function public.staff_two_step_reset(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin can reset a second step'; end if;
  if p_user = auth.uid() then raise exception 'Another admin has to reset your own'; end if;
  if not exists (select 1 from public.profiles where id = p_user and role in ('admin', 'staff', 'japan')) then raise exception 'Staff accounts only'; end if;
  delete from auth.mfa_factors where user_id = p_user;
  begin
    delete from auth.sessions where user_id = p_user;
  exception when others then raise warning 'sessions not ended for %: %', p_user, sqlerrm;
  end;
end $$;

create or replace function public.check_request() returns void
language plpgsql security definer set search_path = public as $$
declare v_path text := coalesce(current_setting('request.path', true), ''); v_method text := coalesce(current_setting('request.method', true), '');
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return; end if;      -- visitors and the scraper's service key
  -- staff who have passed only the password: nothing but their own profile (to show the right page) and the question about the second step
  if not public.two_step_ok() and exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff', 'japan')) then
    if v_path ~ '/rpc/two_step_state$' then return; end if;
    if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
    raise sqlstate 'PT403' using message = 'two_step_required', hint = 'Type the code from your authenticator app.';
  end if;
  if public.session_ok() then return; end if;
  -- a sign-in that is not the working one may only register its device, and read its own profile (to show the right page)
  if v_path ~ '/rpc/claim_device$' then return; end if;
  if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
  -- a suspended Partner dealer: only their membership, their payments and invoices, and sending a slip
  if v_path ~ '/rpc/(my_membership|plan_contact|my_money|my_late|money_inv_view|money_slip_submit)$' and public.membership_held() then return; end if;
  if v_path ~ '/plans$' and v_method in ('GET', 'HEAD') and public.membership_held() then return; end if;
  raise sqlstate 'PT403' using message = 'device_not_verified', hint = 'This account is in use on another device.';
end $$;

-- the yen rate (as in 48, and Japan staff)
create or replace function public.lite_jpy_rate() returns numeric
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_japan_desk() or public.is_active_ap()) then raise exception 'Not signed in as an active account' using errcode = '42501'; end if;
  return public.current_jpy_rate();
end $$;

-- the names a car file needs, and nothing else about those people
create or replace function public.japan_people() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return jsonb_build_object(
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email)) order by p.contact_name, p.email)
        from public.profiles p where p.role in ('admin', 'staff') and p.status = 'active'), '[]'::jsonb),
    'dealers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.company_name), ''), nullif(btrim(p.contact_name), ''), p.email), 'phone', coalesce(nullif(btrim(p.phone), ''), p.whatsapp),
          'sees_won_price', coalesce(t.sees_won_price, false), 'deposit_pct', m.deposit_pct) order by coalesce(nullif(btrim(p.company_name), ''), p.contact_name, p.email))
        from public.profiles p left join public.dealer_terms t on t.ap_id = p.id left join public.dealer_money m on m.ap_id = p.id
        where p.role = 'ap_holder' and p.status = 'active'), '[]'::jsonb));
end $$;
revoke all on function public.japan_people() from public, anon;
grant execute on function public.japan_people() to authenticated;

-- ── 2. what the car file charges the dealer ──
alter table public.car_files add column if not exists cif_charge_jpy    numeric(12,0) check (cif_charge_jpy >= 0);      -- CIF and shipping. Empty: not set yet
alter table public.car_files add column if not exists inland_charge_jpy numeric(12,0) check (inland_charge_jpy >= 0);
alter table public.car_files add column if not exists body_markup_jpy   numeric(12,0) check (body_markup_jpy >= 0);     -- our mark-up on the car
alter table public.car_files add column if not exists body_on_top       boolean not null default false;                  -- only for a dealer who sees the winning price: charge the mark-up as well
alter table public.car_files add column if not exists giveback_jpy      numeric(12,0) not null default 0 check (giveback_jpy >= 0);
alter table public.car_files add column if not exists export_port       text;

drop policy if exists car_files_staff on public.car_files;
create policy car_files_staff on public.car_files for all to authenticated using (public.is_japan_desk()) with check (public.is_japan_desk());

-- as in 92, and CIF and discount belong to the bid too
create or replace function public.car_files_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare system_ boolean := coalesce(current_setting('car.sync', true), '') = 'on';
begin
  if tg_op = 'INSERT' then
    if new.bid_id is not null and not system_ then raise exception 'Open the file from the bid order'; end if;
    return new;
  end if;
  new.updated_at := now();
  if new.no is distinct from old.no then raise exception 'The file number cannot change'; end if;
  if system_ then return new; end if;
  if new.bid_id is distinct from old.bid_id and new.bid_id is not null then raise exception 'A file cannot be moved to another bid'; end if;
  if old.bid_id is not null and new.bid_id is not null and (
       new.offer_jpy is distinct from old.offer_jpy or new.deal_basis is distinct from old.deal_basis or new.sees_won_price is distinct from old.sees_won_price
       or new.cif_charge_jpy is distinct from old.cif_charge_jpy or new.giveback_jpy is distinct from old.giveback_jpy
       or new.result is distinct from old.result or new.won_price_jpy is distinct from old.won_price_jpy or (new.ap_id is distinct from old.ap_id and (new.ap_id is not null or exists (select 1 from public.profiles where id = old.ap_id)))     -- empty only when that account is gone
       or new.source is distinct from old.source) then
    raise exception 'These come from the bid order: change them there';
  end if;
  return new;
end $$;

-- ── 3. cost lines belong to a car file too ──
alter table public.order_costs add column if not exists file_id         uuid references public.car_files(id) on delete cascade;
alter table public.order_costs add column if not exists refund_status   text not null default 'waiting' check (refund_status in ('waiting', 'returned', 'lost'));
alter table public.order_costs add column if not exists refund_expected date;
alter table public.order_costs add column if not exists refund_received date;
alter table public.order_costs alter column bid_id drop not null;
alter table public.order_costs drop constraint if exists order_costs_has_order;
alter table public.order_costs add constraint order_costs_has_order check (bid_id is not null or file_id is not null);
create index if not exists idx_order_costs_file on public.order_costs (file_id);

insert into public.cost_items (key, label, kind, sort) values ('port_charges', 'Port charges', 'cost', 25), ('deregistration', 'Deregistration', 'cost', 35)
on conflict (key) do nothing;
update public.cost_items set label = 'Consumption tax (refundable)' where key = 'sst' and label = 'SST paid (refundable)';

alter table public.rate_card add column if not exists port text;             -- empty = every port

create or replace function public.order_costs_link() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.file_id is not null then
    select bid_id into new.bid_id from public.car_files where id = new.file_id;
  elsif new.bid_id is not null then
    select id into new.file_id from public.car_files where bid_id = new.bid_id;
  end if;
  return new;
end $$;
drop trigger if exists order_costs_link_trg on public.order_costs;
create trigger order_costs_link_trg before insert on public.order_costs for each row execute function public.order_costs_link();

-- a bid that is removed must not take the file's history with it (as in 92, and the costs)
create or replace function public.car_files_keep_steps() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.order_updates set bid_id = null where bid_id = old.id and file_id is not null;
  update public.order_costs set bid_id = null where bid_id = old.id and file_id is not null;
  return old;
end $$;

-- as in 92, with CIF, discount and the cost lines
create or replace function public.car_file_make(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; b public.bids; l public.lots; p public.profiles;
begin
  select id into v from public.car_files where bid_id = p_bid;
  if v is not null then return v; end if;
  select * into b from public.bids where id = p_bid;
  if b.id is null then raise exception 'Bid not found'; end if;
  select * into l from public.lots where id = b.lot_id;
  select * into p from public.profiles where id = b.ap_id;
  perform set_config('car.sync', 'on', true);
  insert into public.car_files (source, bid_id, lot_id, ap_id, party_name, party_phone, brand, model, mfg_year, grade, color, chassis_no, mileage_km, auction_house, lot_no, auction_date,
                                offer_jpy, deal_basis, sees_won_price, result, won_price_jpy, cif_charge_jpy, giveback_jpy)
  values ('system', b.id, b.lot_id, b.ap_id, coalesce(nullif(btrim(p.company_name), ''), nullif(btrim(p.contact_name), ''), p.email, 'Dealer'), p.phone,
          coalesce(nullif(btrim(l.brand), ''), 'Car'), coalesce(nullif(btrim(l.model), ''), 'from a bid'), case when l.mfg_year between 1950 and 2100 then l.mfg_year end,
          l.grade, l.color, l.chassis_no, case when l.mileage_km >= 0 then l.mileage_km end, l.venue, l.lot_no::text, l.auction_date,
          nullif(coalesce(b.offer_jpy, b.max_bid_jpy), 0), b.deal_basis, b.show_won_price,
          case when b.status = 'won' then 'won' when b.status = 'lost' then 'lost' when b.status in ('cancelled', 'rejected') then 'cancelled' else 'bidding' end,
          case when b.status = 'won' then b.final_price_jpy end,
          case when b.fixed_charge_jpy >= 0 then b.fixed_charge_jpy end, greatest(coalesce(b.giveback_jpy, 0), 0))
  returning id into v;
  perform set_config('car.sync', '', true);
  update public.order_updates set file_id = v where bid_id = b.id and file_id is null;
  update public.order_costs set file_id = v where bid_id = b.id and file_id is null;
  return v;
end $$;

create or replace function public.car_files_follow_bid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('car.sync', 'on', true);
  update public.car_files set
      offer_jpy = nullif(coalesce(new.offer_jpy, new.max_bid_jpy), 0), deal_basis = new.deal_basis, sees_won_price = new.show_won_price,
      cif_charge_jpy = case when new.fixed_charge_jpy >= 0 then new.fixed_charge_jpy end, giveback_jpy = greatest(coalesce(new.giveback_jpy, 0), 0),
      result = case when new.status = 'won' then 'won' when new.status = 'lost' then 'lost' when new.status in ('cancelled', 'rejected') then 'cancelled' else 'bidding' end,
      won_price_jpy = case when new.status = 'won' then new.final_price_jpy end
    where bid_id = new.id;
  perform set_config('car.sync', '', true);
  if new.status = 'won' and old.status is distinct from 'won' then perform public.car_file_make(new.id); end if;
  return null;
end $$;

-- files that exist already take the bid's CIF and discount; bids that already have costs get a file
select set_config('car.sync', 'on', false);
update public.car_files f set cif_charge_jpy = case when b.fixed_charge_jpy >= 0 then b.fixed_charge_jpy end, giveback_jpy = greatest(coalesce(b.giveback_jpy, 0), 0)
  from public.bids b where b.id = f.bid_id;
select set_config('car.sync', '', false);
select public.car_file_make(b.id) from public.bids b
 where b.status not in ('cancelled', 'rejected') and exists (select 1 from public.order_costs c where c.bid_id = b.id) and not exists (select 1 from public.car_files f where f.bid_id = b.id);
update public.order_costs c set file_id = f.id from public.car_files f where f.bid_id = c.bid_id and c.file_id is null;

-- ── 4. what Japan staff may touch ──
drop policy if exists order_updates_japan on public.order_updates;
create policy order_updates_japan on public.order_updates for all to authenticated using (public.is_japan() and file_id is not null) with check (public.is_japan() and file_id is not null);
drop policy if exists order_costs_japan on public.order_costs;
create policy order_costs_japan on public.order_costs for all to authenticated using (public.is_japan() and file_id is not null) with check (public.is_japan() and file_id is not null);
drop policy if exists cost_items_japan on public.cost_items;
create policy cost_items_japan on public.cost_items for select to authenticated using (public.is_japan());
drop policy if exists rate_card_japan on public.rate_card;
create policy rate_card_japan on public.rate_card for all to authenticated using (public.is_japan()) with check (public.is_japan());
drop policy if exists lots_japan on public.lots;
create policy lots_japan on public.lots for select to authenticated using ((select public.is_japan()));

-- ── 5. invoices from a car file ──
alter table public.money_orders add column if not exists file_id    uuid unique references public.car_files(id) on delete set null;
alter table public.money_orders add column if not exists dep_agreed numeric check (dep_agreed between 0 and 100);   -- the deposit % agreed with someone who has no account

-- as in 91, plus inland transport and the body mark-up from the car file
create or replace function public.money_order_from_bid(p_bid uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.bids; ap public.profiles; l public.lots; s public.money_settings; fee numeric; band record; new_id uuid; car_ text; free_ boolean;
        price numeric; all_in boolean; f public.car_files;
begin
  perform public.money_need_staff();
  select * into b from public.bids where id = p_bid;
  if b.id is null or b.status <> 'won' or coalesce(b.final_price_jpy, 0) <= 0 then raise exception 'Only a won bid with a final price can become an order'; end if;
  if exists (select 1 from public.money_orders where bid_id = b.id) then raise exception 'This bid already has an order'; end if;
  select * into ap from public.profiles where id = b.ap_id;
  select * into l from public.lots where id = b.lot_id;
  select * into s from public.money_settings where id;
  select * into f from public.car_files where bid_id = b.id;
  car_ := coalesce(nullif(btrim(concat_ws(' ', l.brand, l.model, l.mfg_year::text, case when l.lot_no is not null then '(' || concat_ws(' lot ', l.venue, l.lot_no::text) || ')' end)), ''), 'Car from a won bid');
  insert into public.money_orders (no, kind, currency, bid_id, file_id, ap_id, party_name, party_phone, party_email, car, lot_id, bought_on, created_name)
  values ('D-' || lpad(nextval('public.money_order_seq')::text, 4, '0'), 'dealer', 'JPY', b.id, f.id, ap.id, coalesce(nullif(ap.company_name, ''), nullif(ap.contact_name, ''), ap.email, 'Dealer'),
          ap.phone, ap.email, car_, b.lot_id, coalesce((b.decided_at at time zone 'Asia/Kuala_Lumpur')::date, public.money_today()), public.money_who())
  returning id into new_id;
  -- the car: the winning price for a dealer who sees it, otherwise the amount they offered
  price := case when b.show_won_price then b.final_price_jpy else coalesce(b.offer_jpy, b.max_bid_jpy) end;
  all_in := not b.show_won_price and b.deal_basis = 'cif';
  insert into public.money_charges (order_id, label, amount, sort)
  values (new_id, case when b.show_won_price then 'Car price at auction' when all_in then 'Car price, CIF and shipping included' else 'Car price' end, price, 1);
  if b.giveback_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Discount', -least(b.giveback_jpy, price), 5); end if;
  -- CIF and shipping on top: the amount agreed on this order, else the CIF table (a Free dealer pays the extra on top)
  if not all_in then
    if b.fixed_charge_jpy is not null then
      if b.fixed_charge_jpy <> 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (agreed)', b.fixed_charge_jpy, 2); end if;
    else
      select value, mode into band from public.cif_rates where active and from_jpy <= price and (to_jpy is null or price < to_jpy) order by from_jpy desc limit 1;
      if band.value is not null then
        fee := case when band.mode = 'percent' then round(price * band.value / 100) else band.value end;
        free_ := public.effective_tier(ap.tier, ap.expires_at) = 'free';
        if free_ then fee := fee + s.normal_extra_jpy; end if;
        if fee <> 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (' || case when free_ then 'normal rate' else 'member rate' end || ')', fee, 2); end if;
      else
        perform public.money_log(new_id, 'No fee band fits this price: add the agent fee by hand');
      end if;
    end if;
    if f.inland_charge_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Inland transport (Japan)', f.inland_charge_jpy, 3); end if;
    if b.show_won_price and f.body_on_top and f.body_markup_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Service charge', f.body_markup_jpy, 4); end if;
  end if;
  perform public.money_log(new_id, 'Order made from the won bid');
  return new_id;
end $$;

-- the invoice of a hand-typed order (a file made from a bid goes through the function above)
create or replace function public.money_order_from_file(p_file uuid, p_deposit_pct numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.car_files; ap public.profiles; new_id uuid; price numeric; all_in boolean; car_ text;
begin
  perform public.money_need_staff();
  select * into f from public.car_files where id = p_file for update;
  if f.id is null then raise exception 'File not found'; end if;
  if f.bid_id is not null then return public.money_order_from_bid(f.bid_id); end if;
  if f.result <> 'won' or coalesce(f.won_price_jpy, 0) <= 0 then raise exception 'Only a won car can be invoiced'; end if;
  if exists (select 1 from public.money_orders where file_id = f.id) then raise exception 'This car file already has an order'; end if;
  price := case when f.sees_won_price then f.won_price_jpy else f.offer_jpy end;
  if coalesce(price, 0) <= 0 then raise exception 'Enter the dealer''s offer on the car file first'; end if;
  all_in := not f.sees_won_price and f.deal_basis = 'cif';
  if not all_in and f.cif_charge_jpy is null then raise exception 'Set the CIF and shipping charge on the car file first'; end if;
  select * into ap from public.profiles where id = f.ap_id;
  if ap.id is null and (p_deposit_pct is null or p_deposit_pct < 0 or p_deposit_pct > 100) then raise exception 'Enter the deposit %% agreed with this dealer (0 to 100)'; end if;
  car_ := concat_ws(' ', f.brand, f.model, f.mfg_year::text, case when f.lot_no is not null then '(' || concat_ws(' lot ', f.auction_house, f.lot_no) || ')' end);
  insert into public.money_orders (no, kind, currency, file_id, ap_id, party_name, party_phone, party_email, car, lot_id, bought_on, created_name, dep_agreed, inv)
  values ('D-' || lpad(nextval('public.money_order_seq')::text, 4, '0'), 'dealer', 'JPY', f.id, ap.id, f.party_name, coalesce(f.party_phone, ap.phone), ap.email, car_, f.lot_id, public.money_today(), public.money_who(),
          case when ap.id is null then p_deposit_pct end,
          jsonb_strip_nulls(jsonb_build_object('make', upper(f.brand), 'model', upper(f.model), 'grade', nullif(upper(f.grade), ''), 'first_reg', f.mfg_year::text,
              'chassis', nullif(upper(f.chassis_no), ''), 'color', nullif(upper(f.color), ''), 'mileage_km', f.mileage_km::text)))
  returning id into new_id;
  insert into public.money_charges (order_id, label, amount, sort)
  values (new_id, case when f.sees_won_price then 'Car price at auction' when all_in then 'Car price, CIF and shipping included' else 'Car price' end, price, 1);
  if not all_in then
    if f.cif_charge_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Agent fee and shipping (agreed)', f.cif_charge_jpy, 2); end if;
    if f.inland_charge_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Inland transport (Japan)', f.inland_charge_jpy, 3); end if;
    if f.sees_won_price and f.body_on_top and f.body_markup_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Service charge', f.body_markup_jpy, 4); end if;
  end if;
  if f.giveback_jpy > 0 then insert into public.money_charges (order_id, label, amount, sort) values (new_id, 'Discount', -least(f.giveback_jpy, price), 5); end if;
  perform public.money_log(new_id, 'Order made from car file ' || f.no);
  return new_id;
end $$;
revoke all on function public.money_order_from_file(uuid, numeric) from public, anon;
grant execute on function public.money_order_from_file(uuid, numeric) to authenticated;

-- the invoice of one car file, for the margin: number and totals only
create or replace function public.car_file_invoice(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders;
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  select m.* into o from public.car_files f join public.money_orders m on m.file_id = f.id or (f.bid_id is not null and m.bid_id = f.bid_id) where f.id = p_file limit 1;
  if o.id is null then return null; end if;
  return jsonb_build_object('id', o.id, 'no', o.no, 'invoice_no', o.invoice_no, 'status', o.status, 'issued', o.invoiced_on is not null,
    'total', (select coalesce(sum(amount), 0) from public.money_charges where order_id = o.id));
end $$;
revoke all on function public.car_file_invoice(uuid) from public, anon;
grant execute on function public.car_file_invoice(uuid) to authenticated;

-- as in 82, with the phone typed on the order when there is no account
create or replace function public.money_inv_buyer(p_order uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('company', coalesce(nullif(btrim(p.company_name), ''), o.party_name), 'address', coalesce(p.address, ''),
    'reg_no', coalesce(p.company_reg_no, ''), 'attn', coalesce(p.contact_name, ''), 'email', coalesce(p.email, ''),
    'tel', coalesce(nullif(btrim(p.phone), ''), p.whatsapp, o.party_phone, ''))
  from public.money_orders o left join public.profiles p on p.id = o.ap_id where o.id = p_order $$;

-- as in 82, with the agreed deposit of someone who has no account
create or replace function public.money_invoice(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; s public.money_settings; pct numeric; c jsonb; no_ text;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' or o.status <> 'open' then raise exception 'Only an open dealer order can be invoiced'; end if;
  if o.invoiced_on is not null then raise exception 'The invoice is already issued'; end if;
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

create or replace function public.money_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; s jsonb; car_ jsonb;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id;
  if o.id is null then raise exception 'Order not found'; end if;
  select data into s from public.invoice_setup where id;
  if o.kind = 'dealer' then car_ := public.money_inv_car(o.id); end if;
  return jsonb_build_object('order', to_jsonb(o) - 'inv_frozen', 'calc', public.money_calc(o.id), 'today', public.money_today(),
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
      'loading_ports', s -> 'loading_ports', 'discharge_ports', s -> 'discharge_ports',
      'company_ok', coalesce(s ->> 'company_name', '') <> '' and coalesce(s ->> 'bank_account', '') <> '',
      'next_no', case when o.invoice_no is null then public.money_inv_number(coalesce(o.invoiced_on, public.money_today()), false) end,
      'same_chassis', coalesce((select jsonb_agg(x.no || ' ' || x.party_name order by x.no) from public.money_orders x
          where x.id <> o.id and x.kind = 'dealer' and x.status in ('open', 'completed') and coalesce(car_ ->> 'chassis', '') <> ''
            and upper(coalesce(x.inv ->> 'chassis', (select l.chassis_no from public.lots l where l.id = x.lot_id), '')) = car_ ->> 'chassis'), '[]')) end);
end $$;

notify pgrst, 'reload schema';

-- check: every column should say true
select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'order_costs' and column_name = 'refund_status') as refunds_tracked,
       not exists (select 1 from public.order_costs c join public.car_files f on f.bid_id = c.bid_id where c.file_id is null) as costs_on_files,
       pg_get_constraintdef((select oid from pg_constraint where conname = 'profiles_role_check' and conrelid = 'public.profiles'::regclass)) like '%japan%' as japan_role,
       not has_function_privilege('anon', 'public.money_order_from_file(uuid, numeric)', 'execute') and not has_function_privilege('anon', 'public.japan_people()', 'execute')
         and not has_function_privilege('anon', 'public.car_file_invoice(uuid)', 'execute') as closed_to_visitors;
