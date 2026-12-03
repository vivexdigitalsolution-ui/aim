-- 82: the Japan company invoice.   Run in the Japan Auction project > SQL Editor, after 81. Safe to run again.
--   An admin types the Japan company (header, logo, signature, bank, terms, ports, numbering) in Orders & money > Japan company.
--   Staff check the vehicle details on each dealer order. Issuing gives the invoice number and keeps a copy of what is printed,
--   so later changes to the company, the dealer or the auction data never alter an old invoice.
--   Dealers get one CIF total; the breakdown of charges stays with staff.

alter table public.profiles add column if not exists company_reg_no text;      -- printed under the dealer's address

alter table public.money_orders add column if not exists invoice_no text;
alter table public.money_orders add column if not exists inv        jsonb not null default '{}';   -- what staff typed over the auction data
alter table public.money_orders add column if not exists inv_frozen jsonb;                          -- what the issued invoice prints
create unique index if not exists money_orders_invoice_no on public.money_orders (invoice_no) where invoice_no is not null;

-- ── 1. Setup, pictures, numbering. No browser reads these tables: only the functions below ──
create table if not exists public.invoice_setup (
  id           boolean primary key default true check (id),
  data         jsonb not null default '{}',
  logo_id      uuid,
  sign_id      uuid,
  updated_at   timestamptz not null default now(),
  updated_name text
);
create table if not exists public.invoice_assets (          -- a new upload is a new row: old invoices keep the picture they were issued with
  id         uuid primary key default gen_random_uuid(),
  kind       text not null check (kind in ('logo', 'sign')),
  data       text not null check (data ~ '^data:image/(png|jpeg);base64,' and length(data) <= 900000),
  created_at timestamptz not null default now()
);
create table if not exists public.invoice_counters (year int primary key, last int not null default 0 check (last >= 0));

do $$
declare t text;
begin
  foreach t in array array['invoice_setup', 'invoice_assets', 'invoice_counters'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

insert into public.invoice_setup (id, data) values (true, jsonb_build_object(
  'loading_ports', jsonb_build_array('YOKOHAMA, JAPAN'),
  'discharge_ports', jsonb_build_array('PORT KLANG, MALAYSIA'),
  'ship_term', 'CIF',
  'below_total', 'Vehicle price, ocean freight and marine insurance included.',
  'no_format', '{YYYY}{SEQ}', 'no_digits', 3,
  'terms', concat_ws(E'\n',
    '1. Pay by bank transfer (T/T) in JPY. All sending, intermediary and receiving bank charges are for the buyer; the full invoiced amount must reach our account.',
    '2. Payment terms: {deposit_pct}% deposit and {balance_pct}% balance. The {deposit_pct}% deposit must be received within {deposit_days} days of the invoice date, by {deposit_due}.',
    '3. A B/L copy will be provided promptly after issuance. Quote Invoice No. {invoice_no} and email the transfer receipt to {email}. A transfer receipt is not confirmation of cleared funds. The original B/L or cargo release authorization will be provided only after full payment is received.',
    '4. The buyer must arrange the required import permits, including AP, and import clearance, and pay Malaysian import duties and taxes.',
    '5. Late payment suspends shipment and B/L release. Additional storage, demurrage and related costs caused by late payment are payable by the buyer at documented actual cost, without duplicate charges.')
)) on conflict (id) do nothing;

-- ── 2. Helpers (not callable from a browser) ──
create or replace function public.money_inv_format(p_year int, p_month int, p_seq int) returns text
language sql stable security definer set search_path = public as $$
  select replace(replace(replace(replace(coalesce(data ->> 'no_format', '{YYYY}{SEQ}'),
    '{YYYY}', p_year::text), '{YY}', lpad((p_year % 100)::text, 2, '0')), '{MM}', lpad(p_month::text, 2, '0')),
    '{SEQ}', lpad(p_seq::text, greatest(coalesce((data ->> 'no_digits')::int, 3), length(p_seq::text)), '0'))   -- past 999 it simply grows
  from public.invoice_setup where id $$;

-- takes the next free number of the year (p_keep false = only look)
create or replace function public.money_inv_number(p_day date, p_take boolean) returns text
language plpgsql security definer set search_path = public as $$
declare y int := extract(year from p_day); m int := extract(month from p_day); seq int; n text;
begin
  if p_take then
    insert into public.invoice_counters (year) values (y) on conflict (year) do nothing;
    select last into seq from public.invoice_counters where year = y for update;
  else
    select coalesce((select last from public.invoice_counters where year = y), 0) into seq;
  end if;
  loop
    seq := seq + 1;
    n := public.money_inv_format(y, m, seq);
    exit when not exists (select 1 from public.money_orders where invoice_no = n);
  end loop;
  if p_take then update public.invoice_counters set last = seq where year = y; end if;
  return n;
end $$;

-- the vehicle block: the auction data, with what staff typed laid over it
create or replace function public.money_inv_car(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; l public.lots; d jsonb; s jsonb; fam text; trim_ text;
begin
  select * into o from public.money_orders where id = p_order;
  select * into l from public.lots where id = o.lot_id;
  select data into s from public.invoice_setup where id;
  fam := coalesce(nullif(btrim(l.model_family), ''), split_part(coalesce(l.model, ''), ' ', 1));
  trim_ := case when upper(coalesce(l.model, '')) like upper(fam) || '%' then btrim(substr(l.model, length(fam) + 1)) else coalesce(l.model, '') end;
  d := jsonb_build_object(
    'make', upper(coalesce(l.brand, '')), 'model', upper(coalesce(fam, '')),
    'grade', upper(concat_ws(' ', nullif(trim_, ''), case when l.drive = '4WD' then '4WD' end)),
    'first_reg', upper(concat_ws(' ', to_char(make_date(2000, nullif(l.first_reg_month, 0), 1), 'Mon'), l.mfg_year::text)),
    'chassis', upper(coalesce(l.chassis_no, '')), 'model_code', upper(coalesce(l.model_code, '')),
    'engine_cc', coalesce(l.engine_cc::text, ''), 'fuel', upper(coalesce(l.fuel, '')),
    'color', upper(coalesce(l.color, '')), 'color_code', '',
    'mileage_km', coalesce(l.mileage_km::text, ''), 'seats', coalesce(l.seats::text, ''),
    'loading_port', coalesce(s -> 'loading_ports' ->> 0, ''), 'discharge_port', coalesce(s -> 'discharge_ports' ->> 0, ''),
    'ship_term', coalesce(s ->> 'ship_term', 'CIF'));
  return d || o.inv;
end $$;

create or replace function public.money_inv_buyer(p_order uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('company', coalesce(nullif(btrim(p.company_name), ''), o.party_name), 'address', coalesce(p.address, ''),
    'reg_no', coalesce(p.company_reg_no, ''), 'attn', coalesce(p.contact_name, ''), 'email', coalesce(p.email, ''),
    'tel', coalesce(nullif(btrim(p.phone), ''), p.whatsapp, ''))
  from public.money_orders o left join public.profiles p on p.id = o.ap_id where o.id = p_order $$;

create or replace function public.money_inv_seller() returns jsonb
language sql stable security definer set search_path = public as $$
  select (data - 'loading_ports' - 'discharge_ports' - 'ship_term' - 'no_format' - 'no_digits') || jsonb_build_object('logo_id', logo_id, 'sign_id', sign_id)
  from public.invoice_setup where id $$;

create or replace function public.money_inv_freeze(p_order uuid, p_latest_seller boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; seller jsonb;
begin
  select * into o from public.money_orders where id = p_order;
  seller := o.inv_frozen -> 'seller';
  if p_latest_seller or coalesce(seller ->> 'company_name', '') = '' then seller := public.money_inv_seller(); end if;
  update public.money_orders set inv_frozen = jsonb_build_object('seller', seller, 'buyer', public.money_inv_buyer(p_order), 'car', public.money_inv_car(p_order)) where id = p_order;
end $$;

-- ── 3. Japan company setup ──
create or replace function public.money_inv_setup_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.invoice_setup; today date := public.money_today();
begin
  perform public.money_need_staff();
  select * into s from public.invoice_setup where id;
  return jsonb_build_object('data', s.data,
    'logo', (select data from public.invoice_assets where id = s.logo_id), 'sign', (select data from public.invoice_assets where id = s.sign_id),
    'next_no', public.money_inv_number(today, false), 'year', extract(year from today),
    'next_seq', coalesce((select last from public.invoice_counters where year = extract(year from today)), 0) + 1,
    'jp_account', (select jp_account from public.money_settings where id));
end $$;

create or replace function public.money_inv_setup_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d jsonb; k text; new_id uuid; seq int; lines text;
  texts text[] := array['company_name', 'address', 'tel', 'email', 'bank_name', 'bank_account', 'bank_branch', 'bank_beneficiary', 'bank_swift', 'bank_address', 'beneficiary_address', 'below_total', 'terms', 'ship_term', 'no_format'];
begin
  perform public.money_need_admin();
  select data into d from public.invoice_setup where id for update;
  foreach k in array texts loop
    if p ? k then d := d || jsonb_build_object(k, btrim(coalesce(p ->> k, ''), E' \t\r\n')); end if;
  end loop;
  foreach k in array array['loading_ports', 'discharge_ports'] loop
    if p ? k then
      d := d || jsonb_build_object(k, coalesce((select jsonb_agg(upper(btrim(x)) order by n) from jsonb_array_elements_text(p -> k) with ordinality t(x, n) where btrim(x) <> ''), '[]'::jsonb));
      if jsonb_array_length(d -> k) = 0 then raise exception 'Keep at least one port'; end if;
    end if;
  end loop;
  if p ? 'no_digits' then
    if coalesce((p ->> 'no_digits')::int, 0) not between 1 and 8 then raise exception 'The running number has 1 to 8 digits'; end if;
    d := d || jsonb_build_object('no_digits', (p ->> 'no_digits')::int);
  end if;
  if position('{SEQ}' in d ->> 'no_format') = 0 then raise exception 'The invoice number format needs {SEQ}'; end if;
  if position('{YYYY}' in d ->> 'no_format') = 0 and position('{YY}' in d ->> 'no_format') = 0 then
    raise exception 'The number restarts every year, so the format needs {YYYY} or {YY}'; end if;
  update public.invoice_setup set data = d, updated_at = now(), updated_name = public.money_who() where id;
  foreach k in array array['logo', 'sign'] loop
    continue when not p ? k;
    new_id := null;
    if coalesce(p ->> k, '') <> '' then
      if (p ->> k) !~ '^data:image/(png|jpeg);base64,' or length(p ->> k) > 900000 then raise exception 'Use a PNG or JPG picture that is not too large'; end if;
      insert into public.invoice_assets (kind, data) values (k, p ->> k) returning id into new_id;
    end if;
    if k = 'logo' then update public.invoice_setup set logo_id = new_id where id; else update public.invoice_setup set sign_id = new_id where id; end if;
  end loop;
  if nullif(p ->> 'next_seq', '') is not null then
    seq := (p ->> 'next_seq')::int;
    if seq < 1 then raise exception 'The next number is 1 or more'; end if;
    insert into public.invoice_counters (year, last) values (extract(year from public.money_today()), seq - 1)
      on conflict (year) do update set last = excluded.last;
  end if;
  -- the account dealers see in My payments is the same bank information
  if coalesce(d ->> 'bank_account', '') <> '' then
    lines := concat_ws(E'\n',
      'BANK: ' || nullif(d ->> 'bank_name', ''),
      concat_ws('    ', 'ACCOUNT NUMBER: ' || (d ->> 'bank_account'), 'BRANCH CODE: ' || nullif(d ->> 'bank_branch', '')),
      'BENEFICIARY: ' || nullif(d ->> 'bank_beneficiary', ''),
      'SWIFT CODE: ' || nullif(d ->> 'bank_swift', ''),
      'BANK ADDRESS: ' || nullif(d ->> 'bank_address', ''),
      'BENEFICIARY ADDRESS: ' || nullif(d ->> 'beneficiary_address', ''));
    update public.money_settings set jp_account = lines where id;
  end if;
end $$;

-- ── 4. One order's invoice ──
-- staff before it is issued; afterwards only an admin, and the dealer is told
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
  foreach k in array array['make', 'model', 'grade', 'first_reg', 'chassis', 'model_code', 'engine_cc', 'fuel', 'color', 'color_code', 'mileage_km', 'seats', 'loading_port', 'discharge_port', 'ship_term'] loop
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

-- as in 80, plus the invoice number and the kept copy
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

-- everything the printed page needs: staff, or the dealer it is billed to. One total, no breakdown
create or replace function public.money_inv_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; c jsonb;
begin
  select * into o from public.money_orders where id = p_id;
  if not (public.is_staff() or (public.is_active_ap() and public.session_ok() and o.ap_id = auth.uid())) or o.id is null or o.kind <> 'dealer' then
    raise exception 'Invoice not found'; end if;
  if o.invoiced_on is null then raise exception 'The invoice is not issued yet'; end if;
  if o.invoice_no is null or o.inv_frozen is null then
    raise exception '%', case when public.is_staff() then 'This invoice was issued before the new format. An admin presses "Save invoice details" once to prepare it.' else 'This invoice is being prepared. Please try again later.' end;
  end if;
  c := public.money_calc(o.id);
  return jsonb_build_object('no', o.invoice_no, 'date', o.invoiced_on, 'status', o.status, 'deposit_pct', o.dep_value,
    'deposit_due', o.deposit_due, 'total', c -> 'total', 'deposit', c -> 'deposit',
    'seller', (o.inv_frozen -> 'seller') - 'logo_id' - 'sign_id', 'buyer', o.inv_frozen -> 'buyer', 'car', o.inv_frozen -> 'car',
    'logo', (select data from public.invoice_assets where id = (o.inv_frozen -> 'seller' ->> 'logo_id')::uuid),
    'sign', (select data from public.invoice_assets where id = (o.inv_frozen -> 'seller' ->> 'sign_id')::uuid));
end $$;

-- ── 5. Staff screens: as in 80, plus the invoice ──
create or replace function public.money_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object(
    'today', public.money_today(),
    'settings', (select to_jsonb(s) - 'id' from public.money_settings s where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'invoice_no', o.invoice_no, 'kind', o.kind, 'currency', o.currency, 'party', o.party_name, 'phone', o.party_phone, 'ap_id', o.ap_id,
        'car', o.car, 'pay_type', o.pay_type, 'status', o.status, 'created_at', o.created_at) || public.money_calc(o.id) order by o.created_at desc)
      from public.money_orders o where o.status = 'open' or o.created_at > now() - interval '1 year'), '[]'),
    'ratings', coalesce((select jsonb_object_agg(x.ap_id, public.money_rating(x.ap_id)) from (select distinct ap_id from public.money_orders where kind = 'dealer' and ap_id is not null) x), '{}'),
    'won_bids', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'dealer', coalesce(nullif(p.company_name, ''), p.contact_name, p.email), 'price', b.final_price_jpy,
        'car', concat_ws(' ', l.brand, l.model, l.mfg_year::text)) order by b.decided_at desc)
      from public.bids b join public.profiles p on p.id = b.ap_id left join public.lots l on l.id = b.lot_id
      where b.status = 'won' and coalesce(b.final_price_jpy, 0) > 0 and not exists (select 1 from public.money_orders o where o.bid_id = b.id)), '[]'));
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
    'deposit_pct', (select deposit_pct from public.dealer_money where ap_id = o.ap_id),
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

-- ── 6. Dealer: one total (no breakdown), and the invoice number as the payment reference ──
create or replace function public.my_money() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if not (public.is_active_ap() and public.session_ok()) then raise exception 'Sign in as a dealer'; end if;
  return jsonb_build_object('today', public.money_today(), 'account', (select jp_account from public.money_settings where id),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'invoice_no', o.invoice_no, 'car', o.car, 'currency', o.currency, 'status', o.status, 'invoiced_on', o.invoiced_on,
        'deposit_due', o.deposit_due, 'balance_due', o.balance_due, 'eta', o.eta, 'vessel', o.vessel, 'bl_no', o.bl_no,
        'calc', public.money_calc(o.id) - 'refund_due',
        'payments', coalesce((select jsonb_agg(jsonb_build_object('kind', p.kind, 'amount', p.amount, 'paid_on', p.paid_on, 'status', p.status, 'receipt_no', p.receipt_no,
            'sent_myr', p.sent_myr, 'reason', case when p.status = 'void' then p.void_reason end, 'confirmed_at', p.confirmed_at) order by p.paid_on desc, p.created_at desc)
          from public.money_payments p where p.order_id = o.id and (p.status <> 'void' or p.source = 'dealer')), '[]'),
        'docs', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'path', path) order by created_at) from public.money_docs where order_id = o.id and dealer_visible), '[]')
      ) order by (o.status = 'open') desc, o.created_at desc)
      from public.money_orders o where o.ap_id = me and o.kind = 'dealer' and (o.invoiced_on is not null)), '[]'));
end $$;

-- ── 7. Who may call what ──
do $$
declare f text;
begin
  foreach f in array array['money_inv_format(int,int,int)', 'money_inv_number(date,boolean)', 'money_inv_car(uuid)', 'money_inv_buyer(uuid)', 'money_inv_seller()', 'money_inv_freeze(uuid,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['money_inv_setup_get()', 'money_inv_setup_save(jsonb)', 'money_inv_save(uuid,jsonb,boolean)', 'money_inv_view(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
