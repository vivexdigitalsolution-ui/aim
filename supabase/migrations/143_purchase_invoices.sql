-- 143: PAYABLES step 2: purchase invoices (what suppliers bill us), their lines per car, and the Payables list.
-- One invoice can cover several cars (a USS statement for three cars). Each line belongs to a car, except invoice-wide lines.
-- Saving an invoice writes the car's cost lines (Order costing) as CONFIRMED, with the due date, so the car's profit becomes real. The car price line stays on the invoice only (the won price lives on the car file).
-- Payments against an invoice come in step 3; until then "still to pay" equals the invoice total. Run after 142. Safe to run twice.
create table if not exists public.pay_invoices (
  id uuid primary key default gen_random_uuid(),
  no text not null unique,
  payee_id uuid not null references public.pay_payees(id),
  venue_id uuid references public.pay_venues(id),
  invoice_no text, invoice_date date not null, sale_date date, due_date date,
  bank_id uuid references public.pay_banks(id),
  total_jpy numeric(14,0) not null default 0, note text,
  status text not null default 'open' check (status in ('open', 'void')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists pay_invoices_payee_idx on public.pay_invoices (payee_id, due_date);
create table if not exists public.pay_invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.pay_invoices(id) on delete cascade,
  file_id uuid references public.car_files(id) on delete set null,
  kind text not null default 'other', label text not null,
  amount_jpy numeric(14,0) not null default 0, tax_jpy numeric(14,0) not null default 0, refundable boolean not null default false, sort int not null default 0
);
create index if not exists pay_lines_invoice_idx on public.pay_invoice_lines (invoice_id);
create index if not exists pay_lines_file_idx on public.pay_invoice_lines (file_id);
alter table public.order_costs add column if not exists pay_line_id uuid references public.pay_invoice_lines(id) on delete cascade;
alter table public.pay_invoices enable row level security; alter table public.pay_invoice_lines enable row level security;
revoke all on public.pay_invoices, public.pay_invoice_lines from anon, authenticated;

create or replace function public.pay_invoice_no() returns text language sql volatile as $$
  select 'PI-' || lpad((coalesce(max(nullif(regexp_replace(no, '\D', '', 'g'), '')::int), 0) + 1)::text, 4, '0') from public.pay_invoices $$;

-- the due date from the payee's term (a venue's own term wins)
create or replace function public.pay_due(p_payee uuid, p_venue uuid, p_sale date, p_invoice date) returns date
language plpgsql stable security definer set search_path = public as $$
declare k text; d int; base date;
begin
  select coalesce(v.term_kind, p.term_kind), case when v.term_kind is not null then v.term_days else p.term_days end into k, d
    from public.pay_payees p left join public.pay_venues v on v.id = p_venue and v.payee_id = p.id where p.id = p_payee;
  if k = 'days_after_sale' then base := coalesce(p_sale, p_invoice); return case when base is null then null else base + coalesce(d, 0) end;
  elsif k = 'days_after_invoice' then return case when p_invoice is null then null else p_invoice + coalesce(d, 0) end;
  elsif k = 'end_of_month' then base := coalesce(p_invoice, p_sale); return case when base is null then null else (date_trunc('month', base) + interval '1 month - 1 day')::date end;
  elsif k = 'prepaid' then return coalesce(p_invoice, p_sale);
  end if;
  return null;      -- not set, or the date printed on the invoice: typed by hand
end $$;

-- save a whole invoice. p: id?, payee_id, venue_id?, invoice_no, invoice_date, sale_date?, due_date?, bank_id?, note, check_total? (the total printed on the paper), lines: [{file_id, kind, label, amount, tax, refundable}]
create or replace function public.pay_invoice_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid; pid uuid := (nullif(p ->> 'payee_id', ''))::uuid; vid uuid := (nullif(p ->> 'venue_id', ''))::uuid;
  idate date := (nullif(p ->> 'invoice_date', ''))::date; sdate date := (nullif(p ->> 'sale_date', ''))::date; ddate date := (nullif(p ->> 'due_date', ''))::date;
  chk numeric := (nullif(p ->> 'check_total', ''))::numeric; tot numeric := 0; l jsonb; i int := 0; lid uuid; amt numeric; tx numeric; fid uuid; k text; lab text; ref boolean; pname text; ikey text;
begin
  perform public.money_need_staff();
  select name into pname from public.pay_payees where id = pid;
  if pname is null then raise exception 'Choose who the invoice is from'; end if;
  if idate is null then raise exception 'Enter the invoice date'; end if;
  if vid is not null and not exists (select 1 from public.pay_venues where id = vid and payee_id = pid) then raise exception 'That venue does not belong to this payee'; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Add at least one line'; end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    amt := coalesce((nullif(l ->> 'amount', ''))::numeric, 0); tx := coalesce((nullif(l ->> 'tax', ''))::numeric, 0);
    if amt < 0 or tx < 0 then raise exception 'Amounts cannot be negative'; end if;
    tot := tot + amt + tx;
  end loop;
  if chk is not null and chk <> tot then raise exception 'The lines add up to % but the invoice total you typed is %', tot, chk; end if;
  if ddate is null then ddate := public.pay_due(pid, vid, sdate, idate); end if;
  if id_ is null then
    insert into public.pay_invoices (no, payee_id, venue_id, invoice_no, invoice_date, sale_date, due_date, bank_id, total_jpy, note)
      values (public.pay_invoice_no(), pid, vid, nullif(btrim(p ->> 'invoice_no'), ''), idate, sdate, ddate, (nullif(p ->> 'bank_id', ''))::uuid, tot, nullif(btrim(p ->> 'note'), '')) returning id into id_;
  else
    if not exists (select 1 from public.pay_invoices where id = id_ and status = 'open') then raise exception 'This invoice is void or not found'; end if;
    delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_);
    delete from public.pay_invoice_lines where invoice_id = id_;
    update public.pay_invoices set payee_id = pid, venue_id = vid, invoice_no = nullif(btrim(p ->> 'invoice_no'), ''), invoice_date = idate, sale_date = sdate, due_date = ddate,
      bank_id = (nullif(p ->> 'bank_id', ''))::uuid, total_jpy = tot, note = nullif(btrim(p ->> 'note'), ''), updated_at = now() where id = id_;
  end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    i := i + 1; fid := (nullif(l ->> 'file_id', ''))::uuid; k := coalesce(nullif(l ->> 'kind', ''), 'other'); ref := coalesce((l ->> 'refundable')::boolean, false);
    amt := coalesce((nullif(l ->> 'amount', ''))::numeric, 0); tx := coalesce((nullif(l ->> 'tax', ''))::numeric, 0);
    lab := coalesce(nullif(btrim(l ->> 'label'), ''), k);
    insert into public.pay_invoice_lines (invoice_id, file_id, kind, label, amount_jpy, tax_jpy, refundable, sort) values (id_, fid, k, lab, amt, tx, ref, i) returning id into lid;
    if fid is not null and k <> 'car_price' and amt + tx > 0 then
      ikey := case k when 'auction_fee' then 'auction_fee' when 'transport' then 'land_transport' when 'auto_tax' then 'auto_tax' when 'recycling' then 'recycling' when 'relisting' then 'relisting' else null end;
      if ikey is not null and not exists (select 1 from public.cost_items where key = ikey) then ikey := null; end if;
      insert into public.order_costs (file_id, item_key, label, amount_jpy, refundable_jpy, status, party, due_on, pay_line_id)
        values (fid, ikey, lab, amt + tx, case when ref then amt + tx else 0 end, 'confirmed', pname, ddate, lid);
    end if;
  end loop;
  return id_;
end $$;

create or replace function public.pay_invoice_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = p_id);
  update public.pay_invoices set status = 'void', updated_at = now() where id = p_id;
end $$;

create or replace function public.pay_invoice_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.money_need_staff();
  select jsonb_build_object('id', i.id, 'no', i.no, 'status', i.status, 'payee_id', i.payee_id, 'payee', p.name, 'venue_id', i.venue_id, 'venue', v.name, 'invoice_no', i.invoice_no, 'invoice_date', i.invoice_date, 'sale_date', i.sale_date,
      'due_date', i.due_date, 'bank_id', i.bank_id, 'total', i.total_jpy, 'note', i.note,
      'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'file_id', l.file_id, 'car', c.no, 'car_name', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'kind', l.kind, 'label', l.label, 'amount', l.amount_jpy, 'tax', l.tax_jpy, 'refundable', l.refundable) order by l.sort) from public.pay_invoice_lines l left join public.car_files c on c.id = l.file_id where l.invoice_id = i.id), '[]'::jsonb))
    into r from public.pay_invoices i join public.pay_payees p on p.id = i.payee_id left join public.pay_venues v on v.id = i.venue_id where i.id = p_id;
  return r;
end $$;

-- the list: payees with their invoices, and the won cars still waiting for an invoice
create or replace function public.pay_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object(
    'payees', coalesce((select jsonb_agg(x order by x ->> 'name') from (select jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind, 'term_kind', p.term_kind, 'term_days', p.term_days,
        'invoiced', coalesce(sum(i.total_jpy), 0), 'paid', 0, 'owed', coalesce(sum(i.total_jpy), 0),
        'invoices', coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'venue', v.name, 'invoice_date', i.invoice_date, 'due_date', i.due_date, 'total', i.total_jpy, 'owed', i.total_jpy,
          'late_days', case when i.due_date is not null and i.due_date < current_date then current_date - i.due_date else 0 end,
          'cars', (select string_agg(distinct c.no || ' ' || concat_ws(' ', c.brand, c.model), ' · ') from public.pay_invoice_lines l join public.car_files c on c.id = l.file_id where l.invoice_id = i.id)) order by i.due_date nulls last, i.invoice_date desc) filter (where i.id is not null), '[]'::jsonb)) as x
      from public.pay_payees p join public.pay_invoices i on i.payee_id = p.id and i.status = 'open' left join public.pay_venues v on v.id = i.venue_id where p.active group by p.id) s), '[]'::jsonb),
    'awaiting', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'house', c.auction_house, 'lot_no', c.lot_no, 'sale_date', c.auction_date, 'won_price', c.won_price_jpy) order by c.auction_date desc nulls last)
      from public.car_files c where c.result = 'won' and c.closed_at is null and c.source <> 'stock' and not exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id and l.kind = 'car_price')), '[]'::jsonb));
end $$;

-- the cars one can pick on the invoice form: every open won car
create or replace function public.pay_pick_cars() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'house', c.auction_house, 'lot_no', c.lot_no, 'sale_date', c.auction_date, 'won_price', c.won_price_jpy,
      'has_price_line', exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id and l.kind = 'car_price')) order by c.auction_date desc nulls last, c.no desc)
    from public.car_files c where c.result = 'won' and c.closed_at is null), '[]'::jsonb);
end $$;

revoke all on function public.pay_due(uuid, uuid, date, date), public.pay_invoice_save(jsonb), public.pay_invoice_void(uuid), public.pay_invoice_get(uuid), public.pay_list(), public.pay_pick_cars(), public.pay_invoice_no() from public, anon;
grant execute on function public.pay_due(uuid, uuid, date, date), public.pay_invoice_save(jsonb), public.pay_invoice_void(uuid), public.pay_invoice_get(uuid), public.pay_list(), public.pay_pick_cars(), public.pay_invoice_no() to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.pay_list()') is not null as payables_ready;
