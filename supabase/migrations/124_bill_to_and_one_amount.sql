-- 124: one place for who is billed, one source for the car details, one amount on the dealer invoice.
--  * car_files.bill_company: the dealer's company the invoice is made out to (picked from a list on the car file or on the invoice).
--    It replaces the typed "Invoice name" (the column stays but is no longer used).
--  * the invoice car details (make, model, grade, chassis, engine number, colour, mileage) come from the car file; only the invoice-only
--    fields (first registration, model code, engine size, fuel, colour code, seats, ports, shipping term) are kept on the invoice.
--  * money_invoice_amount_set: the invoice is one line (title and amount). The amount is also kept on the car file (dealer_price_jpy),
--    so the Car progress page shows the same amount.
-- Functions below replace the live versions (read from the database on 2026-12-10) with only the changes named.

alter table public.car_files add column if not exists bill_company uuid references public.dealer_companies(id) on delete set null;
alter table public.car_files add column if not exists dealer_price_jpy numeric;
alter table public.car_files drop constraint if exists car_files_dealer_price_chk;
alter table public.car_files add constraint car_files_dealer_price_chk check (dealer_price_jpy is null or dealer_price_jpy > 0);

-- the company: the car file's pick, then the one on the order (older invoices), then the dealer's only company
create or replace function public.money_inv_company(p_order uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select dc.id from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id)
       join public.dealer_companies dc on dc.id = c.bill_company and dc.active where o.id = p_order limit 1),
    (select dc.id from public.money_orders o join public.dealer_companies dc on dc.id = o.company_id and dc.active where o.id = p_order),
    (select min(dc.id::text)::uuid from public.dealer_companies dc
      where dc.dealer_id = public.money_inv_dealer(p_order) and dc.active
        and (select count(*) from public.dealer_companies x where x.dealer_id = dc.dealer_id and x.active) = 1)) $$;

-- no more exemption for a typed invoice name
create or replace function public.money_inv_needs_pick(p_order uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.money_inv_company(p_order) is null
     and (select count(*) from public.dealer_companies x where x.dealer_id = public.money_inv_dealer(p_order) and x.active) > 1 $$;

-- the buyer: the picked company's full name (no typed invoice name)
create or replace function public.money_inv_buyer(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; p public.profiles; co public.dealer_companies;
begin
  select * into o from public.money_orders where id = p_order;
  select * into p from public.profiles where id = o.ap_id;
  select * into co from public.dealer_companies where id = public.money_inv_company(p_order);
  if co.id is not null then
    return jsonb_build_object('company', co.name, 'address', coalesce(co.address, ''), 'reg_no', coalesce(co.reg_no, ''),
      'attn', coalesce(co.attn, ''), 'email', coalesce(co.email, ''), 'tel', coalesce(co.phone, o.party_phone, ''));
  end if;
  return jsonb_build_object('company', coalesce(nullif(btrim(p.company_name), ''), o.party_name), 'address', coalesce(p.address, ''),
    'reg_no', coalesce(p.company_reg_no, ''), 'attn', coalesce(p.contact_name, ''), 'email', coalesce(p.email, ''),
    'tel', coalesce(nullif(btrim(p.phone), ''), p.whatsapp, o.party_phone, ''));
end $$;

-- the pick shown on the invoice page is the same one
create or replace function public.money_inv_companies(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare did uuid := public.money_inv_dealer(p_order);
begin
  perform public.money_need_staff();
  return jsonb_build_object('dealer', (select name from public.dealers where id = did), 'dealer_id', did,
    'chosen', coalesce((select c.bill_company from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) where o.id = p_order limit 1),
                       (select company_id from public.money_orders where id = p_order)),
    'used', public.money_inv_company(p_order),
    'needs_pick', public.money_inv_needs_pick(p_order),
    'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'reg_no', c.reg_no, 'address', c.address) order by lower(c.name))
                             from public.dealer_companies c where c.dealer_id = did and c.active), '[]'::jsonb));
end $$;

-- picking on the invoice also sets the car file's pick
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
  update public.money_orders set company_id = p_company where id = o.id;
  update public.car_files set bill_company = p_company where id = o.file_id or (o.bid_id is not null and bid_id = o.bid_id);
  if o.invoiced_on is not null then
    perform public.money_inv_freeze(o.id, false);
    perform public.money_log(o.id, 'Invoice company changed to ' || coalesce(co.name, 'the default'));
  else
    perform public.money_log(o.id, 'Invoice made out to ' || coalesce(co.name, 'the default'));
  end if;
end $$;

-- the invoice car details: the car file's values win over the copy kept on the invoice (a hand-typed order has no car file and keeps its own)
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
  if cf.id is not null then
    d := d || jsonb_strip_nulls(jsonb_build_object('make', nullif(upper(btrim(coalesce(cf.brand, ''))), ''), 'model', nullif(upper(btrim(coalesce(cf.model, ''))), ''),
      'grade', nullif(upper(btrim(coalesce(cf.grade, ''))), ''), 'chassis', nullif(upper(btrim(coalesce(cf.chassis_no, ''))), ''),
      'color', nullif(upper(btrim(coalesce(cf.color, ''))), ''), 'mileage_km', cf.mileage_km::text));
    return d || (o.inv - array['make', 'model', 'grade', 'chassis', 'engine_no', 'color', 'mileage_km']);
  end if;
  return d || o.inv;
end $$;

-- which car file an order belongs to (the invoice page links to it)
create or replace function public.money_order_file(p_order uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select c.id from public.money_orders o join public.car_files c on c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id)
   where o.id = p_order and public.is_staff() limit 1 $$;

-- the dealer invoice is one line: a title and an amount. The amount is also kept on the car file.
create or replace function public.money_invoice_amount_set(p_id uuid, p_label text, p_amount numeric) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; before_ numeric; lbl text := btrim(coalesce(p_label, ''));
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has an invoice amount'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if o.invoiced_on is not null and not public.is_admin() then raise exception 'The invoice is issued: only an admin can change it'; end if;
  if lbl = '' then raise exception 'Give the invoice line a title'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'The amount must be above zero'; end if;
  select coalesce(sum(amount), 0) into before_ from public.money_charges where order_id = o.id;
  delete from public.money_charges where order_id = o.id;
  insert into public.money_charges (order_id, label, amount, sort) values (o.id, lbl, p_amount, 1);
  update public.car_files set dealer_price_jpy = p_amount where id = o.file_id or (o.bid_id is not null and bid_id = o.bid_id);
  if p_amount <> before_ then
    perform public.money_log(o.id, 'Invoice amount changed from ' || public.money_fmt('JPY', before_) || ' to ' || public.money_fmt('JPY', p_amount));
    if o.invoiced_on is not null then perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || o.no || ' changed', 'New total ' || public.money_fmt('JPY', p_amount)); end if;
  end if;
end $$;

-- the helper functions (company, needs_pick, buyer, car) are used inside the other functions only: no grants here, as before
do $$ declare f text;
begin
  foreach f in array array['money_inv_companies(uuid)', 'money_inv_company_set(uuid,uuid)', 'money_order_file(uuid)', 'money_invoice_amount_set(uuid,text,numeric)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- check: the two columns and the new functions (expect 2, 2)
select (select count(*) from information_schema.columns where table_name = 'car_files' and column_name in ('bill_company', 'dealer_price_jpy')) as new_columns,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('money_order_file', 'money_invoice_amount_set')) as new_functions;
