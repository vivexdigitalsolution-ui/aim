-- 144: PAYABLES step 3: payments to suppliers, the bank fee, the slip, the invoice file, and matching money-out on the bank statement.
-- A payment is recorded when we send money (payee, our paying account, date, amount, bank fee, reference no., slip). It pays one or more purchase invoices.
-- It is "floating" until Accounts match it to a money-out line of the bank statement; then it is cleared: the invoices' cost lines get their paid date and the bank fee becomes a cost, shared equally by the cars paid.
-- Files go to R2 under payables/<uuid>/<file> (the file worker asks pay_file_auth). Run after 143. Safe to run twice. The file worker has to be deployed again.
alter table public.pay_invoices add column if not exists file_path text, add column if not exists file_name text;
create table if not exists public.pay_payments (
  id uuid primary key default gen_random_uuid(),
  payee_id uuid not null references public.pay_payees(id),
  bank_account_id uuid not null references public.bank_accounts(id),
  paid_on date not null, amount_jpy numeric(14,0) not null check (amount_jpy > 0), fee_jpy numeric(10,0) not null default 0 check (fee_jpy >= 0),
  reference text, slip_path text, slip_name text, note text,
  status text not null default 'recorded' check (status in ('recorded', 'cleared', 'void')),
  cleared_on date, bank_line_id uuid references public.bank_lines(id), cleared_name text,
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now()
);
create unique index if not exists pay_payments_ref_uq on public.pay_payments (upper(btrim(reference))) where reference is not null and status <> 'void';
create table if not exists public.pay_payment_lines (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.pay_payments(id) on delete cascade,
  invoice_id uuid not null references public.pay_invoices(id),
  amount_jpy numeric(14,0) not null check (amount_jpy > 0)
);
create index if not exists pay_pl_invoice_idx on public.pay_payment_lines (invoice_id);
alter table public.order_costs add column if not exists pay_payment_id uuid references public.pay_payments(id) on delete cascade;     -- the bank fee of a payment
alter table public.pay_payments enable row level security; alter table public.pay_payment_lines enable row level security;
revoke all on public.pay_payments, public.pay_payment_lines from anon, authenticated;

-- the file worker: may this person put or read a file at this path? (staff of the money screens)
create or replace function public.pay_file_auth(p_path text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  return coalesce(p_path, '') ~ '^payables/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,120}$'
     and public.staff_in(array['payables', 'orders_money', 'costing', 'japan_company', 'jp_cash']);
end $$;

-- what is paid on an invoice: cleared (in the bank) and floating (sent, not cleared yet)
create or replace function public.pay_inv_paid(p_invoice uuid, out cleared numeric, out floating numeric) language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.amount_jpy) filter (where p.status = 'cleared'), 0), coalesce(sum(l.amount_jpy) filter (where p.status = 'recorded'), 0)
    from public.pay_payment_lines l join public.pay_payments p on p.id = l.payment_id where l.invoice_id = p_invoice $$;

-- p: payee_id, bank_account_id, paid_on, amount (on the slip), fee, reference, slip_path, slip_name, note, lines: [{invoice_id, amount}]
create or replace function public.pay_payment_record(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := (nullif(p ->> 'payee_id', ''))::uuid; bk uuid := (nullif(p ->> 'bank_account_id', ''))::uuid; day_ date := (nullif(p ->> 'paid_on', ''))::date;
  amt numeric := coalesce((nullif(p ->> 'amount', ''))::numeric, 0); fee numeric := coalesce((nullif(p ->> 'fee', ''))::numeric, 0); ref_ text := nullif(btrim(p ->> 'reference'), ''); slip text := nullif(p ->> 'slip_path', '');
  l jsonb; inv public.pay_invoices; a numeric; tot numeric := 0; c numeric; f numeric; id_ uuid;
begin
  perform public.money_need_staff();
  if not exists (select 1 from public.pay_payees where id = pid) then raise exception 'Choose who was paid'; end if;
  if not exists (select 1 from public.bank_accounts where id = bk and active) then raise exception 'Choose the account the money was sent from'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the money was sent (not in the future)'; end if;
  if amt <= 0 then raise exception 'Enter the amount on the transfer slip'; end if;
  if fee < 0 then raise exception 'The bank fee cannot be negative'; end if;
  if slip is null then raise exception 'Upload the transfer slip'; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Choose which invoice this pays'; end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    a := coalesce((nullif(l ->> 'amount', ''))::numeric, 0);
    select * into inv from public.pay_invoices where id = (l ->> 'invoice_id')::uuid and status = 'open' and payee_id = pid for update;
    if inv.id is null then raise exception 'An invoice is not from this payee or is void'; end if;
    if a <= 0 then raise exception 'Enter an amount for each chosen invoice'; end if;
    select cleared, floating into c, f from public.pay_inv_paid(inv.id);
    if a > inv.total_jpy - c - f then raise exception 'Invoice % only has % left to pay', coalesce(inv.invoice_no, inv.no), inv.total_jpy - c - f; end if;
    tot := tot + a;
  end loop;
  if tot <> amt then raise exception 'The invoices add up to % but the slip says %', tot, amt; end if;
  insert into public.pay_payments (payee_id, bank_account_id, paid_on, amount_jpy, fee_jpy, reference, slip_path, slip_name, note, created_name)
    values (pid, bk, day_, amt, fee, ref_, slip, nullif(p ->> 'slip_name', ''), nullif(btrim(p ->> 'note'), ''), public.money_who()) returning id into id_;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    insert into public.pay_payment_lines (payment_id, invoice_id, amount_jpy) values (id_, (l ->> 'invoice_id')::uuid, (l ->> 'amount')::numeric);
  end loop;
  return id_;
exception when unique_violation then raise exception 'This reference number is already recorded';
end $$;

create or replace function public.pay_payment_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  update public.pay_payments set status = 'void' where id = p_id and status = 'recorded';
  if not found then raise exception 'Only a payment that has not cleared in the bank can be voided'; end if;
end $$;

-- the payments waiting for the bank, for the reconciliation page
create or replace function public.pay_open_payments(p_account uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'payee', y.name, 'amount', p.amount_jpy, 'fee', p.fee_jpy, 'paid_on', p.paid_on, 'reference', p.reference, 'slip_path', p.slip_path,
      'invoices', (select string_agg(coalesce(i.invoice_no, i.no), ', ') from public.pay_payment_lines l join public.pay_invoices i on i.id = l.invoice_id where l.payment_id = p.id)) order by p.paid_on, p.created_at)
    from public.pay_payments p join public.pay_payees y on y.id = p.payee_id where p.status = 'recorded' and p.bank_account_id = p_account), '[]'::jsonb);
end $$;

-- money-out lines of one account with what they are matched to
create or replace function public.pay_out_lines(p_account uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return coalesce((select jsonb_agg(q.z order by q.tx_date desc, q.seq desc) from (
    select jsonb_build_object('id', l.id, 'tx_date', l.tx_date, 'description', l.description, 'out_amt', l.out_amt, 'status', l.status, 'note', l.note, 'charge_for', l.charge_for,
        'payment', (select jsonb_build_object('id', p.id, 'payee', y.name, 'amount', p.amount_jpy, 'reference', p.reference) from public.pay_payments p join public.pay_payees y on y.id = p.payee_id where p.bank_line_id = l.id and p.status = 'cleared')) as z, l.tx_date, l.seq
      from public.bank_lines l where l.bank_account_id = p_account and l.out_amt > 0 and l.tx_date >= public.money_today() - 120 limit 600) q), '[]'::jsonb);
end $$;

-- match one money-out line to a payment we recorded
create or replace function public.pay_bank_match(p_line uuid, p_payment uuid) returns void
language plpgsql security definer set search_path = public as $$
declare ln public.bank_lines; pay public.pay_payments; bank_ text; ord record; m int; per numeric; k int := 0; fl record; inv record; c numeric; f numeric;
begin
  perform public.money_need_clearer();
  select * into ln from public.bank_lines where id = p_line for update;
  if ln.id is null or ln.status <> 'open' or ln.out_amt <= 0 then raise exception 'This bank line is not open money out'; end if;
  select * into pay from public.pay_payments where id = p_payment for update;
  if pay.id is null or pay.status <> 'recorded' then raise exception 'This payment is no longer waiting for the bank'; end if;
  if pay.bank_account_id <> ln.bank_account_id then raise exception 'The payment was sent from another bank account'; end if;
  if ln.out_amt <> pay.amount_jpy and ln.out_amt <> pay.amount_jpy + pay.fee_jpy then
    raise exception 'The bank line is % but the payment is % (with the % fee: %)', ln.out_amt, pay.amount_jpy, pay.fee_jpy, pay.amount_jpy + pay.fee_jpy; end if;
  if ln.tx_date < pay.paid_on then raise exception 'The money cannot leave the bank before the date on the slip'; end if;
  select nickname into bank_ from public.bank_accounts where id = ln.bank_account_id;
  update public.pay_payments set status = 'cleared', cleared_on = ln.tx_date, bank_line_id = ln.id, cleared_name = public.money_who() where id = pay.id;
  update public.bank_lines set status = 'matched', matched_on = now(), matched_name = public.money_who(), note = 'Payment to ' || (select name from public.pay_payees where id = pay.payee_id) where id = ln.id;
  for fl in select * from public.bank_lines where charge_for = ln.id and status = 'open' loop
    update public.bank_lines set status = 'matched', matched_on = now(), matched_name = public.money_who(), note = 'Bank fee of the transfer on ' || to_char(ln.tx_date, 'DD Mon YYYY') where id = fl.id;
  end loop;
  -- the invoices this payment finished: their cost lines are paid
  for inv in select distinct i.id from public.pay_payment_lines l join public.pay_invoices i on i.id = l.invoice_id where l.payment_id = pay.id loop
    select cleared, floating into c, f from public.pay_inv_paid(inv.id);
    if c >= (select total_jpy from public.pay_invoices where id = inv.id) then
      update public.order_costs set paid_on = ln.tx_date, paid_ref = coalesce(pay.reference, 'STMT') where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = inv.id);
    end if;
  end loop;
  -- the bank fee is a cost of the cars paid, shared equally
  if pay.fee_jpy > 0 then
    select count(distinct l.file_id) into m from public.pay_payment_lines pl join public.pay_invoice_lines l on l.invoice_id = pl.invoice_id where pl.payment_id = pay.id and l.file_id is not null;
    if m > 0 then
      per := trunc(pay.fee_jpy / m);
      for ord in select distinct l.file_id from public.pay_payment_lines pl join public.pay_invoice_lines l on l.invoice_id = pl.invoice_id where pl.payment_id = pay.id and l.file_id is not null order by 1 loop
        k := k + 1;
        insert into public.order_costs (file_id, item_key, label, amount_jpy, status, party, note, paid_on, paid_ref, pay_payment_id)
        values (ord.file_id, 'bank_jp', 'Bank charge (Japan)', per + case when k = 1 then pay.fee_jpy - per * m else 0 end, 'confirmed', bank_,
                'Transfer fee, shared by ' || m || ' car' || case when m = 1 then '' else 's' end, ln.tx_date, pay.reference, pay.id);
      end loop;
    end if;
  end if;
end $$;

-- undo a match made by mistake
create or replace function public.pay_bank_unmatch(p_payment uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pay public.pay_payments;
begin
  perform public.money_need_clearer();
  select * into pay from public.pay_payments where id = p_payment for update;
  if pay.id is null or pay.status <> 'cleared' then raise exception 'This payment is not cleared'; end if;
  update public.bank_lines set status = 'open', note = null, matched_on = null, matched_name = null where id = pay.bank_line_id or charge_for = pay.bank_line_id and note like 'Bank fee of the transfer%';
  delete from public.order_costs where pay_payment_id = pay.id;
  update public.order_costs set paid_on = null, paid_ref = null where pay_line_id in (select l.id from public.pay_invoice_lines l join public.pay_payment_lines pl on pl.invoice_id = l.invoice_id where pl.payment_id = pay.id);
  update public.pay_payments set status = 'recorded', cleared_on = null, bank_line_id = null, cleared_name = null where id = pay.id;
end $$;

-- payments list (all, or one payee / one invoice)
create or replace function public.pay_payments_list(p_invoice uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'payee', y.name, 'paid_on', p.paid_on, 'amount', p.amount_jpy, 'fee', p.fee_jpy, 'reference', p.reference, 'slip_path', p.slip_path, 'slip_name', p.slip_name, 'status', p.status,
      'cleared_on', p.cleared_on, 'bank', b.nickname, 'by', p.created_name,
      'invoices', (select string_agg(coalesce(i.invoice_no, i.no), ', ') from public.pay_payment_lines l join public.pay_invoices i on i.id = l.invoice_id where l.payment_id = p.id),
      'this', (select sum(l.amount_jpy) from public.pay_payment_lines l where l.payment_id = p.id and l.invoice_id = p_invoice)) order by p.paid_on desc, p.created_at desc)
    from public.pay_payments p join public.pay_payees y on y.id = p.payee_id join public.bank_accounts b on b.id = p.bank_account_id
   where p.status <> 'void' and (p_invoice is null or exists (select 1 from public.pay_payment_lines l where l.payment_id = p.id and l.invoice_id = p_invoice))), '[]'::jsonb);
end $$;

-- the invoice and the list now know what is paid (replace the 143 versions)
create or replace function public.pay_invoice_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.money_need_staff();
  select jsonb_build_object('id', i.id, 'no', i.no, 'status', i.status, 'payee_id', i.payee_id, 'payee', p.name, 'venue_id', i.venue_id, 'venue', v.name, 'invoice_no', i.invoice_no, 'invoice_date', i.invoice_date, 'sale_date', i.sale_date,
      'due_date', i.due_date, 'bank_id', i.bank_id, 'total', i.total_jpy, 'note', i.note, 'file_path', i.file_path, 'file_name', i.file_name,
      'cleared', (select cleared from public.pay_inv_paid(i.id)), 'floating', (select floating from public.pay_inv_paid(i.id)),
      'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'file_id', l.file_id, 'car', c.no, 'car_name', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'kind', l.kind, 'label', l.label, 'amount', l.amount_jpy, 'tax', l.tax_jpy, 'refundable', l.refundable) order by l.sort) from public.pay_invoice_lines l left join public.car_files c on c.id = l.file_id where l.invoice_id = i.id), '[]'::jsonb))
    into r from public.pay_invoices i join public.pay_payees p on p.id = i.payee_id left join public.pay_venues v on v.id = i.venue_id where i.id = p_id;
  return r;
end $$;

create or replace function public.pay_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object(
    'payees', coalesce((select jsonb_agg(x order by x ->> 'name') from (select jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind, 'term_kind', p.term_kind, 'term_days', p.term_days,
        'invoiced', sum(i.total_jpy), 'owed', sum(i.total_jpy - pd.cleared - pd.floating), 'floating', sum(pd.floating),
        'invoices', jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'venue', v.name, 'invoice_date', i.invoice_date, 'due_date', i.due_date, 'total', i.total_jpy,
          'owed', i.total_jpy - pd.cleared - pd.floating, 'floating', pd.floating, 'cleared', pd.cleared,
          'late_days', case when i.due_date is not null and i.due_date < current_date and i.total_jpy - pd.cleared - pd.floating > 0 then current_date - i.due_date else 0 end,
          'cars', (select string_agg(distinct c.no || ' ' || concat_ws(' ', c.brand, c.model), ' · ') from public.pay_invoice_lines l join public.car_files c on c.id = l.file_id where l.invoice_id = i.id)) order by i.due_date nulls last, i.invoice_date desc)) as x
      from public.pay_payees p join public.pay_invoices i on i.payee_id = p.id and i.status = 'open' left join public.pay_venues v on v.id = i.venue_id
      cross join lateral public.pay_inv_paid(i.id) pd where p.active group by p.id) s), '[]'::jsonb),
    'awaiting', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'car', concat_ws(' ', c.brand, c.model), 'chassis', c.chassis_no, 'house', c.auction_house, 'lot_no', c.lot_no, 'sale_date', c.auction_date, 'won_price', c.won_price_jpy) order by c.auction_date desc nulls last)
      from public.car_files c where c.result = 'won' and c.closed_at is null and c.source <> 'stock' and not exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id and l.kind = 'car_price')), '[]'::jsonb));
end $$;

-- an invoice with a payment against it cannot be voided (void or unmatch the payment first)
create or replace function public.pay_invoice_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  if exists (select 1 from public.pay_payment_lines l join public.pay_payments p on p.id = l.payment_id where l.invoice_id = p_id and p.status <> 'void') then
    raise exception 'A payment is recorded against this invoice. Void that payment first.'; end if;
  delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = p_id);
  update public.pay_invoices set status = 'void', updated_at = now() where id = p_id;
end $$;
revoke all on function public.pay_file_auth(text), public.pay_inv_paid(uuid), public.pay_payment_record(jsonb), public.pay_payment_void(uuid), public.pay_open_payments(uuid), public.pay_out_lines(uuid), public.pay_bank_match(uuid, uuid), public.pay_bank_unmatch(uuid), public.pay_payments_list(uuid) from public, anon;
grant execute on function public.pay_file_auth(text), public.pay_inv_paid(uuid), public.pay_payment_record(jsonb), public.pay_payment_void(uuid), public.pay_open_payments(uuid), public.pay_out_lines(uuid), public.pay_bank_match(uuid, uuid), public.pay_bank_unmatch(uuid), public.pay_payments_list(uuid) to authenticated;
-- file_path and file_name are saved by this small function (the 143 save function is left as it is)
create or replace function public.pay_invoice_file(p_id uuid, p_path text, p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  update public.pay_invoices set file_path = nullif(p_path, ''), file_name = nullif(p_name, '') where id = p_id;
end $$;
revoke all on function public.pay_invoice_file(uuid, text, text) from public, anon; grant execute on function public.pay_invoice_file(uuid, text, text) to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.pay_bank_match(uuid,uuid)') is not null as payments_ready;
