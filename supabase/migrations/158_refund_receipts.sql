-- 158: refund claims and refund receipts.
--  - each refund records whether it has been claimed (submitted) and on which day
--  - money that comes back is recorded as a receipt (tax office, JARC or auction house) with its file, paying one or several refunds
--  - Accounts confirm the receipt on Bank reconciliation: only then are its refunds "returned"
--  - editing a purchase invoice keeps the claim date and the receipt
-- Run in the Supabase SQL Editor after 157. Safe to run again.
alter table public.order_costs add column if not exists refund_submitted date;
create sequence if not exists public.refund_receipt_seq;
create table if not exists public.refund_receipts (
  id uuid primary key default gen_random_uuid(),
  no text not null unique,
  source text not null check (source in ('tax_office', 'jarc', 'auction', 'other')),
  payer text not null,
  received_on date not null,
  bank_account_id uuid not null references public.bank_accounts(id),
  amount_jpy numeric(14,0) not null check (amount_jpy > 0),
  note text, file_path text not null, file_name text,
  status text not null default 'recorded' check (status in ('recorded', 'cleared', 'void')),
  cleared_on date, bank_line_id uuid references public.bank_lines(id) on delete set null, cleared_name text,
  created_name text, created_at timestamptz not null default now()
);
-- what each receipt pays, and how the refund stood before it (for void and undo)
create table if not exists public.refund_receipt_lines (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references public.refund_receipts(id) on delete cascade,
  cost_id uuid not null,
  file_id uuid references public.car_files(id) on delete set null,
  item_key text, label text,
  got_jpy numeric(14,0) not null check (got_jpy > 0),
  prev_status text not null, prev_refundable numeric, prev_received date
);
create index if not exists refund_receipt_lines_idx on public.refund_receipt_lines (receipt_id);
alter table public.refund_receipts enable row level security; alter table public.refund_receipt_lines enable row level security;
revoke all on public.refund_receipts, public.refund_receipt_lines from anon, authenticated;
alter table public.order_costs add column if not exists refund_receipt_id uuid references public.refund_receipts(id);
-- the copy of replaced lines keeps them too
alter table public.order_costs_removed add column if not exists refund_submitted date;
alter table public.order_costs_removed add column if not exists refund_receipt_id uuid;

-- the cost line a receipt line points at; a purchase invoice edit makes new rows, so fall back to the same car and cost
create or replace function public.refund_cost_of(p_receipt uuid, p_cost uuid, p_file uuid, p_item text, p_label text) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select id from public.order_costs where id = p_cost and refund_receipt_id = p_receipt),
    (select id from public.order_costs where refund_receipt_id = p_receipt and file_id = p_file and coalesce(item_key, label) = coalesce(p_item, p_label) order by id limit 1)) $$;
revoke all on function public.refund_cost_of(uuid, uuid, uuid, text, text) from public, anon, authenticated;

-- p: source, payer, received_on, bank_account_id, amount, note, file_path, file_name, lines: [{cost_id, got}]
create or replace function public.refund_receipt_save(p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare rid uuid; rno text; l jsonb; c public.order_costs; got numeric; tot numeric := 0;
  amt numeric := (nullif(p ->> 'amount', ''))::numeric; d date := (nullif(p ->> 'received_on', ''))::date; bank uuid := (nullif(p ->> 'bank_account_id', ''))::uuid;
begin
  perform public.money_need_staff();
  if nullif(btrim(p ->> 'payer'), '') is null then raise exception 'Choose who paid the refund'; end if;
  if d is null or d > public.money_today() + 1 then raise exception 'Enter the date the money was received'; end if;
  if not exists (select 1 from public.bank_accounts where id = bank) then raise exception 'Choose the bank account it was paid into'; end if;
  if coalesce(p ->> 'file_path', '') !~ '^payables/' then raise exception 'Attach the receipt'; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Tick the refunds this money pays'; end if;
  select coalesce(sum((x ->> 'got')::numeric), 0) into tot from jsonb_array_elements(p -> 'lines') x;
  if amt is null or amt <> tot then raise exception 'The ticked refunds add up to % but the receipt is %', tot, coalesce(amt, 0); end if;
  rno := 'RF-' || lpad(nextval('public.refund_receipt_seq')::text, 4, '0');
  insert into public.refund_receipts (no, source, payer, received_on, bank_account_id, amount_jpy, note, file_path, file_name, created_name)
    values (rno, coalesce(nullif(p ->> 'source', ''), 'other'), btrim(p ->> 'payer'), d, bank, amt, nullif(btrim(p ->> 'note'), ''), p ->> 'file_path', p ->> 'file_name', public.money_who()) returning id into rid;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    select * into c from public.order_costs where id = (l ->> 'cost_id')::uuid for update;
    got := (l ->> 'got')::numeric;
    if c.id is null or c.file_id is null or coalesce(c.refundable_jpy, 0) <= 0 or c.refund_status = 'lost' then raise exception 'One of the refunds is no longer open. Reload the page.'; end if;
    if c.refund_receipt_id is not null then raise exception 'One of the refunds already has a receipt. Reload the page.'; end if;
    if got <= 0 or got <> trunc(got) or got > c.amount_jpy then raise exception 'A refund of % cannot be more than the % recorded', got, c.amount_jpy; end if;
    insert into public.refund_receipt_lines (receipt_id, cost_id, file_id, item_key, label, got_jpy, prev_status, prev_refundable, prev_received)
      values (rid, c.id, c.file_id, c.item_key, c.label, got, c.refund_status, c.refundable_jpy, c.refund_received);
    -- one already marked returned takes the receipt's amount at once; a waiting one changes when the bank confirms
    update public.order_costs set refund_receipt_id = rid, refundable_jpy = case when refund_status = 'returned' then got else refundable_jpy end, updated_at = now() where id = c.id;
  end loop;
  return rno;
end $$;

create or replace function public.refund_receipt_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.refund_receipts; l public.refund_receipt_lines; cid uuid;
begin
  perform public.money_need_staff();
  select * into r from public.refund_receipts where id = p_id for update;
  if r.id is null or r.status = 'void' then raise exception 'Receipt not found'; end if;
  if r.status = 'cleared' then raise exception 'Accounts have matched this receipt. Undo the match on Bank reconciliation first.'; end if;
  for l in select * from public.refund_receipt_lines where receipt_id = p_id loop
    cid := public.refund_cost_of(p_id, l.cost_id, l.file_id, l.item_key, l.label);
    update public.order_costs set refund_receipt_id = null, updated_at = now(),
        refundable_jpy = case when l.prev_status = 'returned' then l.prev_refundable else refundable_jpy end where id = cid;
  end loop;
  update public.refund_receipts set status = 'void' where id = p_id;
end $$;

create or replace function public.refund_bank_match(p_line uuid, p_receipt uuid) returns void
language plpgsql security definer set search_path = public as $$
declare ln public.bank_lines; r public.refund_receipts; l public.refund_receipt_lines; cid uuid;
begin
  perform public.money_need_clearer();
  select * into ln from public.bank_lines where id = p_line for update;
  if ln.id is null or ln.status <> 'open' or ln.in_amt <= 0 then raise exception 'This bank line is not open money in'; end if;
  select * into r from public.refund_receipts where id = p_receipt for update;
  if r.id is null or r.status <> 'recorded' then raise exception 'This receipt is no longer waiting for the bank'; end if;
  if r.bank_account_id <> ln.bank_account_id then raise exception 'The receipt was paid into another bank account'; end if;
  if ln.in_amt <> r.amount_jpy then raise exception 'The bank line is % but the receipt is %', ln.in_amt, r.amount_jpy; end if;
  for l in select * from public.refund_receipt_lines where receipt_id = p_receipt loop
    cid := public.refund_cost_of(p_receipt, l.cost_id, l.file_id, l.item_key, l.label);
    if cid is null then raise exception 'A refund of this receipt is no longer on its car. Void the receipt and record it again.'; end if;
    update public.order_costs set refund_status = 'returned', refundable_jpy = l.got_jpy, refund_received = ln.tx_date, updated_at = now() where id = cid;
  end loop;
  update public.refund_receipts set status = 'cleared', cleared_on = ln.tx_date, bank_line_id = ln.id, cleared_name = public.money_who() where id = r.id;
  update public.bank_lines set status = 'matched', matched_on = now(), matched_name = public.money_who(), note = 'Refund ' || r.no || ' from ' || r.payer where id = ln.id;
end $$;

create or replace function public.refund_bank_unmatch(p_receipt uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.refund_receipts; l public.refund_receipt_lines; cid uuid;
begin
  perform public.money_need_clearer();
  select * into r from public.refund_receipts where id = p_receipt for update;
  if r.id is null or r.status <> 'cleared' then raise exception 'This receipt is not matched'; end if;
  for l in select * from public.refund_receipt_lines where receipt_id = p_receipt loop
    cid := public.refund_cost_of(p_receipt, l.cost_id, l.file_id, l.item_key, l.label);
    update public.order_costs set refund_status = l.prev_status, refund_received = l.prev_received, updated_at = now(),
        refundable_jpy = case when l.prev_status = 'returned' then l.got_jpy else amount_jpy end where id = cid;
  end loop;
  update public.bank_lines set status = 'open', note = null, matched_on = null, matched_name = null where id = r.bank_line_id;
  update public.refund_receipts set status = 'recorded', cleared_on = null, bank_line_id = null, cleared_name = null where id = r.id;
end $$;

-- the receipts, newest first (not the void ones)
create or replace function public.refund_receipts_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'source', r.source, 'payer', r.payer, 'received_on', r.received_on, 'bank_account_id', r.bank_account_id,
      'bank', (select b.nickname from public.bank_accounts b where b.id = r.bank_account_id), 'amount', r.amount_jpy, 'note', r.note, 'file_path', r.file_path, 'file_name', r.file_name,
      'status', r.status, 'cleared_on', r.cleared_on, 'bank_line_id', r.bank_line_id, 'by', r.created_name,
      'lines', coalesce((select jsonb_agg(jsonb_build_object('cost_id', l.cost_id, 'file_id', l.file_id, 'item_key', l.item_key, 'label', l.label, 'got', l.got_jpy, 'car', c.no) order by c.no, l.label)
          from public.refund_receipt_lines l left join public.car_files c on c.id = l.file_id where l.receipt_id = r.id), '[]'::jsonb)) order by r.created_at desc)
    from public.refund_receipts r where r.status <> 'void'), '[]'::jsonb);
end $$;
revoke all on function public.refund_receipt_save(jsonb), public.refund_receipt_void(uuid), public.refund_bank_match(uuid, uuid), public.refund_bank_unmatch(uuid), public.refund_receipts_list() from public, anon;
grant execute on function public.refund_receipt_save(jsonb), public.refund_receipt_void(uuid), public.refund_bank_match(uuid, uuid), public.refund_bank_unmatch(uuid), public.refund_receipts_list() to authenticated;

-- Japan staff who handle refunds may upload and open the receipt files
create or replace function public.pay_file_auth(p_path text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  return coalesce(p_path, '') ~ '^payables/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,120}$'
     and public.staff_in(array['payables', 'orders_money', 'costing', 'japan_company', 'jp_cash', 'jp_refunds']);
end $$;

-- ── purchase invoices keep the claim and the receipt ── (156's versions, with refund_submitted and refund_receipt_id carried over)
create or replace function public.pay_line_costs(p_line uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l record; k text; lab text; amt numeric; refamt numeric; new_id uuid; house text; ids uuid[]; one uuid; old public.order_costs;
begin
  select pl.file_id, pl.kind, pl.label, pl.amount_jpy, pl.tax_jpy, pl.refundable, i.id as inv, i.due_date, coalesce(v.name, y.name) as party into l
    from public.pay_invoice_lines pl join public.pay_invoices i on i.id = pl.invoice_id join public.pay_payees y on y.id = i.payee_id left join public.pay_venues v on v.id = i.venue_id
   where pl.id = p_line;
  if l.file_id is null then return; end if;
  if l.kind = 'car_price' then      -- the price itself is the winning price on the car; its tax comes back after export
    k := 'sst'; lab := 'Consumption tax (car price)'; amt := l.tax_jpy; refamt := l.tax_jpy;
  else
    amt := l.amount_jpy + l.tax_jpy; refamt := case when l.refundable then amt else 0 end; lab := l.label;
    k := case l.kind when 'transport' then 'land_transport' else l.kind end;
  end if;
  if coalesce(amt, 0) <= 0 then return; end if;
  if not exists (select 1 from public.cost_items where key = k) then k := null; end if;
  insert into public.order_costs (file_id, item_key, label, amount_jpy, refundable_jpy, status, party, due_on, pay_line_id)
    values (l.file_id, k, lab, amt, refamt, 'confirmed', l.party, l.due_date, p_line) returning id into new_id;
  if k is null then return; end if;
  select lower(btrim(coalesce(auction_house, ''))) into house from public.car_files where id = l.file_id;
  -- old lines of the same cost. The Excel sheet calls the auction fee "Handling fee", paid to the auction house
  select array_agg(o.id) into ids from public.order_costs o
   where o.file_id = l.file_id and o.pay_line_id is null and o.pay_payment_id is null
     and ((o.item_key = k and not (k = 'handling' and lower(btrim(coalesce(o.party, ''))) = house))
       or (k = 'auction_fee' and o.item_key = 'handling' and lower(btrim(coalesce(o.party, ''))) = house));
  if ids is null then return; end if;
  -- every estimate of this cost goes; of the others only the one with the same amount, or the only one there is
  select id into one from public.order_costs where id = any(ids) and status <> 'estimate' and amount_jpy = amt order by id limit 1;
  if one is null and (select count(*) from public.order_costs where id = any(ids) and status <> 'estimate') = 1 then
    select id into one from public.order_costs where id = any(ids) and status <> 'estimate'; end if;
  for old in select * from public.order_costs where id = any(ids) and (status = 'estimate' or id = one) loop
    update public.order_costs set
        refund_status = case when old.refund_status <> 'waiting' then old.refund_status else refund_status end,
        refundable_jpy = case when old.refund_status <> 'waiting' then old.refundable_jpy else refundable_jpy end,
        refund_expected = coalesce(old.refund_expected, refund_expected), refund_received = coalesce(old.refund_received, refund_received),
        refund_submitted = coalesce(old.refund_submitted, refund_submitted), refund_receipt_id = coalesce(old.refund_receipt_id, refund_receipt_id),
        paid_on = coalesce(old.paid_on, paid_on), paid_ref = coalesce(old.paid_ref, paid_ref)
      where id = new_id;
    insert into public.order_costs_removed
      select * from jsonb_populate_record(null::public.order_costs_removed, to_jsonb(old) || jsonb_build_object('removed_at', now(), 'removed_by_invoice', l.inv));
    delete from public.order_costs where id = old.id;
  end loop;
end $$;
revoke all on function public.pay_line_costs(uuid) from public, anon, authenticated;

create or replace function public.pay_invoice_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid; pid uuid := (nullif(p ->> 'payee_id', ''))::uuid; vid uuid := (nullif(p ->> 'venue_id', ''))::uuid;
  idate date := (nullif(p ->> 'invoice_date', ''))::date; sdate date := (nullif(p ->> 'sale_date', ''))::date; ddate date := (nullif(p ->> 'due_date', ''))::date;
  chk numeric := (nullif(p ->> 'check_total', ''))::numeric; tot numeric := 0; l jsonb; i int := 0; lid uuid; amt numeric; tx numeric; fid uuid; k text; lab text; ref boolean; pname text; keep jsonb;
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
    -- what was recorded on the cost lines since (claim, tax came back, paid) stays with them
    select jsonb_agg(to_jsonb(o)) into keep from public.order_costs o
     where o.pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_)
       and (o.refund_status <> 'waiting' or o.paid_on is not null or o.refund_expected is not null or o.refund_submitted is not null or o.refund_receipt_id is not null);
    delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_);
    delete from public.pay_invoice_lines where invoice_id = id_;
    perform public.pay_costs_restore(id_);
    update public.pay_invoices set payee_id = pid, venue_id = vid, invoice_no = nullif(btrim(p ->> 'invoice_no'), ''), invoice_date = idate, sale_date = sdate, due_date = ddate,
      bank_id = (nullif(p ->> 'bank_id', ''))::uuid, total_jpy = tot, note = nullif(btrim(p ->> 'note'), ''), updated_at = now() where id = id_;
  end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    i := i + 1; fid := (nullif(l ->> 'file_id', ''))::uuid; k := coalesce(nullif(l ->> 'kind', ''), 'other'); ref := coalesce((l ->> 'refundable')::boolean, false);
    amt := coalesce((nullif(l ->> 'amount', ''))::numeric, 0); tx := coalesce((nullif(l ->> 'tax', ''))::numeric, 0);
    lab := coalesce(nullif(btrim(l ->> 'label'), ''), k);
    insert into public.pay_invoice_lines (invoice_id, file_id, kind, label, amount_jpy, tax_jpy, refundable, sort) values (id_, fid, k, lab, amt, tx, ref, i) returning id into lid;
    perform public.pay_line_costs(lid);
  end loop;
  if keep is not null then
    update public.order_costs o
       set refund_status = x.refund_status, refundable_jpy = case when x.refund_status <> 'waiting' then x.refundable_jpy else o.refundable_jpy end,
           refund_expected = x.refund_expected, refund_received = x.refund_received, refund_submitted = x.refund_submitted, refund_receipt_id = x.refund_receipt_id,
           paid_on = coalesce(x.paid_on, o.paid_on), paid_ref = coalesce(x.paid_ref, o.paid_ref)
      from jsonb_populate_recordset(null::public.order_costs, keep) x
     where o.pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_) and o.file_id = x.file_id and coalesce(o.item_key, o.label) = coalesce(x.item_key, x.label);
    -- a refund that has a receipt may not disappear with the edit
    if exists (select 1 from jsonb_populate_recordset(null::public.order_costs, keep) x where x.refund_receipt_id is not null
        and not exists (select 1 from public.order_costs o where o.refund_receipt_id = x.refund_receipt_id and o.file_id = x.file_id and coalesce(o.item_key, o.label) = coalesce(x.item_key, x.label))) then
      raise exception 'A refund receipt is recorded against a line you removed or moved. Void that receipt first.'; end if;
  end if;
  return id_;
end $$;

create or replace function public.pay_invoice_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  if exists (select 1 from public.pay_payment_lines l join public.pay_payments p on p.id = l.payment_id where l.invoice_id = p_id and p.status <> 'void') then
    raise exception 'A payment is recorded against this invoice. Void that payment first.'; end if;
  if exists (select 1 from public.order_costs o join public.pay_invoice_lines l on l.id = o.pay_line_id where l.invoice_id = p_id and o.refund_receipt_id is not null) then
    raise exception 'A refund receipt is recorded against this invoice. Void that receipt first.'; end if;
  delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = p_id);
  perform public.pay_costs_restore(p_id);
  update public.pay_invoices set status = 'void', updated_at = now() where id = p_id;
end $$;

select 'ready' as refund_receipts;
