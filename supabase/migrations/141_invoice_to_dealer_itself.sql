-- 141: an invoice can be made out to the dealer itself or to one of the dealer's AP companies.
-- Until now a dealer with one company had it forced, and "the dealer itself" could not be chosen. A new flag on the order (company_self) records
-- the choice "the dealer itself" (the dealer's own details: the login's company name, address and registration, or the name on the order when there is no login).
-- Same functions as live on 2026-12-12 (read from the database), each with the flag added. Run after 140. Safe to run twice.
alter table public.money_orders add column if not exists company_self boolean not null default false;

create or replace function public.money_inv_company(p_order uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select case when coalesce((select o.company_self from public.money_orders o where o.id = p_order), false) then null else coalesce(
    (select dc.id from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id)
       join public.dealer_companies dc on dc.id = c.bill_company and dc.active where o.id = p_order limit 1),
    (select dc.id from public.money_orders o join public.dealer_companies dc on dc.id = o.company_id and dc.active where o.id = p_order),
    (select min(dc.id::text)::uuid from public.dealer_companies dc
      where dc.dealer_id = public.money_inv_dealer(p_order) and dc.active
        and (select count(*) from public.dealer_companies x where x.dealer_id = dc.dealer_id and x.active) = 1)) end $$;

create or replace function public.money_inv_needs_pick(p_order uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.money_inv_company(p_order) is null
     and not coalesce((select o.company_self from public.money_orders o where o.id = p_order), false)
     and (select count(*) from public.dealer_companies x where x.dealer_id = public.money_inv_dealer(p_order) and x.active) > 1 $$;

create or replace function public.money_inv_companies(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare did uuid := public.money_inv_dealer(p_order);
begin
  perform public.money_need_staff();
  return jsonb_build_object('dealer', (select name from public.dealers where id = did), 'dealer_id', did,
    'self', coalesce((select company_self from public.money_orders where id = p_order), false),
    'chosen', coalesce((select c.bill_company from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) where o.id = p_order limit 1),
                       (select company_id from public.money_orders where id = p_order)),
    'used', public.money_inv_company(p_order),
    'needs_pick', public.money_inv_needs_pick(p_order),
    'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'reg_no', c.reg_no, 'address', c.address) order by lower(c.name))
                             from public.dealer_companies c where c.dealer_id = did and c.active), '[]'::jsonb));
end $$;

-- choosing one of the dealer's companies also ends "the dealer itself"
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
  update public.money_orders set company_id = p_company, company_self = false where id = o.id;
  update public.car_files set bill_company = p_company where id = o.file_id or (o.bid_id is not null and bid_id = o.bid_id);
  if o.invoiced_on is not null then
    perform public.money_inv_freeze(o.id, false);
    perform public.money_log(o.id, 'Invoice company changed to ' || coalesce(co.name, 'the default'));
  else
    perform public.money_log(o.id, 'Invoice made out to ' || coalesce(co.name, 'the default'));
  end if;
end $$;

-- the invoice is made out to the dealer itself
create or replace function public.money_inv_bill_dealer(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; nm text;
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has this invoice'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if o.invoiced_on is not null and not public.is_admin() then raise exception 'The invoice is issued: only an admin can change it'; end if;
  update public.money_orders set company_id = null, company_self = true where id = o.id;
  update public.car_files set bill_company = null where id = o.file_id or (o.bid_id is not null and bid_id = o.bid_id);
  select d.name into nm from public.dealers d where d.id = public.money_inv_dealer(p_order);
  if o.invoiced_on is not null then
    perform public.money_inv_freeze(o.id, false);
    perform public.money_log(o.id, 'Invoice company changed to the dealer itself: ' || coalesce(nm, o.party_name));
  else
    perform public.money_log(o.id, 'Invoice made out to the dealer itself: ' || coalesce(nm, o.party_name));
  end if;
end $$;
revoke all on function public.money_inv_bill_dealer(uuid) from public, anon;
grant execute on function public.money_inv_bill_dealer(uuid) to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.money_inv_bill_dealer(uuid)') is not null as bill_dealer_ready;
