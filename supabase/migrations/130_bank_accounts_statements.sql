-- 130: several company bank accounts, bank statements, and matching bank lines to our records.
--  * bank_accounts: one is the default. The default is copied into the invoice company setup and the dealer payment details, so every NEW invoice prints it.
--    An issued invoice keeps the seller details it was issued with (inv_frozen), and its order remembers the account (money_orders.bank_account_id).
--  * money_payments.bank_account_id: the account a dealer transfer was settled to (settlement chooses it, starting from the invoice's account)
--  * bank_statements / bank_lines: the real bank transactions, read from a CSV or PDF statement in the browser and saved here. Money in and money out are both kept.
--    A foreign transfer fee on the same day as a foreign transfer is paired with it (charge_for).
--  * bank_match: Accounts match one bank line to one or more of our records. The records are cleared with the statement date and amount, and the paired bank charge
--    becomes a cost on each car paid by that transfer (shared equally between the cars).
--  * the unique bank reference rule now lets the records of ONE combined transfer share a reference (it used to refuse them)
-- settlement_record, settlement_payments and clearing_list are the 128 / 126 / 129 versions with the bank account added. Run after 129. Safe to run twice.

-- ── 1. accounts ──
create table if not exists public.bank_accounts (
  id uuid primary key default gen_random_uuid(),
  nickname text not null check (btrim(nickname) <> ''),
  bank_name text, account_no text not null check (btrim(account_no) <> ''), branch_code text, swift text, beneficiary text, bank_address text, beneficiary_address text,
  currency text not null default 'JPY' references public.currencies(code),
  is_default boolean not null default false, active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists bank_accounts_default_uq on public.bank_accounts ((true)) where is_default;
create unique index if not exists bank_accounts_no_uq on public.bank_accounts (account_no, coalesce(branch_code, ''));
create unique index if not exists bank_accounts_nick_uq on public.bank_accounts (lower(btrim(nickname)));
alter table public.bank_accounts enable row level security;
revoke all on public.bank_accounts from anon, authenticated;

-- the account already typed in the company profile becomes the first account and the default
insert into public.bank_accounts (nickname, bank_name, account_no, branch_code, swift, beneficiary, bank_address, beneficiary_address, currency, is_default)
select 'Main account', nullif(d ->> 'bank_name', ''), d ->> 'bank_account', nullif(d ->> 'bank_branch', ''), nullif(d ->> 'bank_swift', ''), nullif(d ->> 'bank_beneficiary', ''),
       nullif(d ->> 'bank_address', ''), nullif(d ->> 'beneficiary_address', ''), 'JPY', true
  from (select data as d from public.invoice_setup where id) s
 where coalesce(d ->> 'bank_account', '') <> '' and not exists (select 1 from public.bank_accounts);

alter table public.money_orders add column if not exists bank_account_id uuid references public.bank_accounts(id);
alter table public.money_payments add column if not exists bank_account_id uuid references public.bank_accounts(id);
create index if not exists money_payments_bank_idx on public.money_payments (bank_account_id);

-- an invoice remembers the default account when it is issued
create or replace function public.money_order_bank() returns trigger language plpgsql as $$
begin
  if new.invoiced_on is not null and new.bank_account_id is null then new.bank_account_id := (select id from public.bank_accounts where is_default); end if;
  return new;
end $$;
drop trigger if exists money_order_bank on public.money_orders;
create trigger money_order_bank before insert or update on public.money_orders for each row execute function public.money_order_bank();
update public.money_orders set bank_account_id = (select id from public.bank_accounts where is_default) where invoiced_on is not null and bank_account_id is null;
update public.money_payments p set bank_account_id = coalesce((select o.bank_account_id from public.money_orders o where o.id = p.order_id), (select id from public.bank_accounts where is_default)) where p.bank_account_id is null;

-- combined transfers: the records of one transfer may share a reference
drop index if exists public.money_payments_ref_uq;
create unique index money_payments_ref_uq on public.money_payments (upper(btrim(bank_ref)), coalesce(transfer_group, id))
  where status in ('recorded', 'confirmed') and btrim(coalesce(bank_ref, '')) <> '';

-- the default account is copied to where invoices and dealers read it
create or replace function public.bank_sync_default() returns void language plpgsql security definer set search_path = public as $$
declare a public.bank_accounts; lines text;
begin
  select * into a from public.bank_accounts where is_default;
  if a.id is null then return; end if;
  update public.invoice_setup set data = data || jsonb_build_object('bank_name', coalesce(a.bank_name, ''), 'bank_account', a.account_no, 'bank_branch', coalesce(a.branch_code, ''), 'bank_swift', coalesce(a.swift, ''),
      'bank_beneficiary', coalesce(a.beneficiary, ''), 'bank_address', coalesce(a.bank_address, ''), 'beneficiary_address', coalesce(a.beneficiary_address, '')),
    updated_at = now(), updated_name = public.money_who() where id;
  lines := concat_ws(E'\n',
    'BANK: ' || nullif(a.bank_name, ''), concat_ws('    ', 'ACCOUNT NUMBER: ' || a.account_no, 'BRANCH CODE: ' || nullif(a.branch_code, '')),
    'BENEFICIARY: ' || nullif(a.beneficiary, ''), 'SWIFT CODE: ' || nullif(a.swift, ''), 'BANK ADDRESS: ' || nullif(a.bank_address, ''), 'BENEFICIARY ADDRESS: ' || nullif(a.beneficiary_address, ''));
  update public.money_settings set jp_account = lines where id;
end $$;

create or replace function public.bank_account_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := nullif(p ->> 'id', '')::uuid; nick text := nullif(btrim(p ->> 'nickname'), ''); no_ text := nullif(btrim(p ->> 'account_no'), '');
  br text := nullif(btrim(p ->> 'branch_code'), ''); cur text := upper(coalesce(nullif(btrim(p ->> 'currency'), ''), 'JPY')); isdef boolean;
begin
  perform public.money_need_admin();
  if nick is null then raise exception 'Give the account a nickname'; end if;
  if no_ is null then raise exception 'Enter the account number'; end if;
  if not exists (select 1 from public.currencies where code = cur) then raise exception 'Unknown currency %', cur; end if;
  if exists (select 1 from public.bank_accounts where lower(btrim(nickname)) = lower(nick) and id is distinct from id_) then raise exception 'Another account already has this nickname'; end if;
  if exists (select 1 from public.bank_accounts where account_no = no_ and coalesce(branch_code, '') = coalesce(br, '') and id is distinct from id_) then raise exception 'This account is already in the list'; end if;
  if id_ is null then
    insert into public.bank_accounts (nickname, bank_name, account_no, branch_code, swift, beneficiary, bank_address, beneficiary_address, currency, is_default)
    values (nick, nullif(btrim(p ->> 'bank_name'), ''), no_, br, nullif(btrim(p ->> 'swift'), ''), nullif(btrim(p ->> 'beneficiary'), ''), nullif(btrim(p ->> 'bank_address'), ''),
            nullif(btrim(p ->> 'beneficiary_address'), ''), cur, not exists (select 1 from public.bank_accounts)) returning id, is_default into id_, isdef;
  else
    update public.bank_accounts set nickname = nick, bank_name = nullif(btrim(p ->> 'bank_name'), ''), account_no = no_, branch_code = br, swift = nullif(btrim(p ->> 'swift'), ''),
      beneficiary = nullif(btrim(p ->> 'beneficiary'), ''), bank_address = nullif(btrim(p ->> 'bank_address'), ''), beneficiary_address = nullif(btrim(p ->> 'beneficiary_address'), ''), currency = cur
     where id = id_ returning is_default into isdef;
    if not found then raise exception 'Account not found'; end if;
  end if;
  if isdef then perform public.bank_sync_default(); end if;
  return id_;
end $$;

create or replace function public.bank_account_default(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  if not exists (select 1 from public.bank_accounts where id = p_id and active) then raise exception 'Choose an active account'; end if;
  update public.bank_accounts set is_default = false where is_default and id <> p_id;
  update public.bank_accounts set is_default = true where id = p_id;
  perform public.bank_sync_default();
end $$;

create or replace function public.bank_account_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  if not p_active and exists (select 1 from public.bank_accounts where id = p_id and is_default) then raise exception 'Make another account the default first'; end if;
  update public.bank_accounts set active = p_active where id = p_id;
end $$;

-- ── 2. statements and lines ──
create table if not exists public.bank_statements (
  id uuid primary key default gen_random_uuid(),
  bank_account_id uuid not null references public.bank_accounts(id),
  file_name text, file_path text, period_from date, period_to date, opening numeric, closing numeric,
  line_count int not null default 0, new_count int not null default 0, in_total numeric not null default 0, out_total numeric not null default 0,
  uploaded_name text, created_at timestamptz not null default now()
);
create table if not exists public.bank_lines (
  id uuid primary key default gen_random_uuid(),
  statement_id uuid not null references public.bank_statements(id) on delete cascade,
  bank_account_id uuid not null references public.bank_accounts(id),
  tx_date date not null, seq int not null, description text not null,
  out_amt numeric not null default 0 check (out_amt >= 0), in_amt numeric not null default 0 check (in_amt >= 0), balance numeric,
  dedupe text not null,
  charge_for uuid references public.bank_lines(id) on delete set null,
  status text not null default 'open' check (status in ('open', 'matched', 'ignored')),
  note text, matched_on timestamptz, matched_name text,
  created_at timestamptz not null default now(),
  unique (bank_account_id, dedupe)
);
create index if not exists bank_lines_acct_idx on public.bank_lines (bank_account_id, tx_date desc, seq desc);
create table if not exists public.bank_line_matches (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.bank_lines(id) on delete cascade,
  payment_id uuid not null unique references public.money_payments(id),
  amount numeric not null, created_at timestamptz not null default now()
);
alter table public.bank_statements enable row level security;
alter table public.bank_lines enable row level security;
alter table public.bank_line_matches enable row level security;
revoke all on public.bank_statements, public.bank_lines, public.bank_line_matches from anon, authenticated;

create or replace function public.bank_accounts_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'nickname', a.nickname, 'bank_name', a.bank_name, 'account_no', a.account_no, 'branch_code', a.branch_code, 'swift', a.swift,
      'beneficiary', a.beneficiary, 'bank_address', a.bank_address, 'beneficiary_address', a.beneficiary_address, 'currency', a.currency, 'is_default', a.is_default, 'active', a.active,
      'waiting_n', (select count(*) from public.money_payments p where p.bank_account_id = a.id and p.status = 'recorded' and p.kind <> 'refund'),
      'waiting_total', (select coalesce(sum(p.amount), 0) from public.money_payments p where p.bank_account_id = a.id and p.status = 'recorded' and p.kind <> 'refund'),
      'open_lines', (select count(*) from public.bank_lines l where l.bank_account_id = a.id and l.status = 'open' and l.in_amt > 0),
      'last_statement_to', (select max(s.period_to) from public.bank_statements s where s.bank_account_id = a.id)) order by a.is_default desc, a.active desc, a.nickname) from public.bank_accounts a), '[]'::jsonb);
end $$;

-- p: file_name, file_path, period_from, period_to, lines = [{date, desc, out, in, bal}] OLDEST FIRST. The balance must add up from line to line.
create or replace function public.bank_statement_import(p_account uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.bank_accounts; st uuid; x jsonb; n int := 0; added int := 0; skipped int := 0; prev numeric; opening numeric; closing numeric; li uuid;
  d date; o_ numeric; i_ numeric; b_ numeric; ds text; lastin uuid; lastdate date; tin numeric := 0; tout numeric := 0; dmin date; dmax date;
begin
  perform public.money_need_clearer();
  select * into a from public.bank_accounts where id = p_account;
  if a.id is null or not a.active then raise exception 'Choose an active bank account'; end if;
  if jsonb_typeof(p -> 'lines') <> 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'The statement has no lines'; end if;
  for x in select * from jsonb_array_elements(p -> 'lines') loop
    n := n + 1; d := (x ->> 'date')::date; o_ := coalesce((x ->> 'out')::numeric, 0); i_ := coalesce((x ->> 'in')::numeric, 0); b_ := (x ->> 'bal')::numeric;
    if o_ < 0 or i_ < 0 or b_ is null then raise exception 'Line % is not readable', n; end if;
    if n = 1 then opening := b_ - i_ + o_; elsif prev + i_ - o_ <> b_ then raise exception 'The balance does not add up at line % (%). A line may be missing from the statement.', n, x ->> 'desc'; end if;
    prev := b_; closing := b_; tin := tin + i_; tout := tout + o_; dmin := least(coalesce(dmin, d), d); dmax := greatest(coalesce(dmax, d), d);
  end loop;
  insert into public.bank_statements (bank_account_id, file_name, file_path, period_from, period_to, opening, closing, line_count, in_total, out_total, uploaded_name)
  values (a.id, nullif(p ->> 'file_name', ''), nullif(p ->> 'file_path', ''), coalesce((nullif(p ->> 'period_from', ''))::date, dmin), coalesce((nullif(p ->> 'period_to', ''))::date, dmax), opening, closing, n, tin, tout, public.money_who())
  returning id into st;
  n := 0;
  for x in select * from jsonb_array_elements(p -> 'lines') loop
    n := n + 1; d := (x ->> 'date')::date; o_ := coalesce((x ->> 'out')::numeric, 0); i_ := coalesce((x ->> 'in')::numeric, 0); b_ := (x ->> 'bal')::numeric; ds := btrim(coalesce(x ->> 'desc', ''));
    li := null;
    insert into public.bank_lines (statement_id, bank_account_id, tx_date, seq, description, out_amt, in_amt, balance, dedupe)
    values (st, a.id, d, n, ds, o_, i_, b_, md5(d::text || '|' || ds || '|' || o_::text || '|' || i_::text || '|' || b_::text))
    on conflict (bank_account_id, dedupe) do nothing returning id into li;
    if li is null then skipped := skipped + 1; continue; end if;
    added := added + 1;
    -- a foreign transfer fee on the same day belongs to the foreign transfer just before it
    if i_ > 0 and ds like '%外貨送金%' and ds not like '%手数料%' then lastin := li; lastdate := d;
    elsif o_ > 0 and ds like '%外貨送金手数料%' and lastin is not null and lastdate = d then update public.bank_lines set charge_for = lastin where id = li; lastin := null; end if;
  end loop;
  if added = 0 then raise exception 'Nothing new: every line of this statement is already on file'; end if;
  update public.bank_statements set new_count = added where id = st;
  return jsonb_build_object('statement_id', st, 'added', added, 'skipped', skipped, 'opening', opening, 'closing', closing);
end $$;

-- the reconciliation home for one account: records waiting on our side, the statements, and the totals
create or replace function public.bank_recon_data(p_account uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.bank_accounts;
begin
  perform public.money_need_clearer();
  select * into a from public.bank_accounts where id = p_account;
  if a.id is null then raise exception 'Bank account not found'; end if;
  return jsonb_build_object('today', public.money_today(),
    'account', jsonb_build_object('id', a.id, 'nickname', a.nickname, 'bank_name', a.bank_name, 'account_no', a.account_no, 'currency', a.currency, 'is_default', a.is_default),
    'records', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'no', m.no, 'invoice_no', m.invoice_no, 'party', m.party_name, 'car', m.car, 'kind', p.kind, 'amount', p.amount,
        'transfer_on', coalesce(p.transfer_on, p.paid_on), 'transfer_group', p.transfer_group, 'slip_path', p.slip_path, 'bank_ref', p.bank_ref) order by coalesce(p.transfer_on, p.paid_on), p.created_at)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'recorded' and p.kind <> 'refund' and p.bank_account_id = a.id), '[]'),
    'statements', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'file_name', s.file_name, 'file_path', s.file_path, 'period_from', s.period_from, 'period_to', s.period_to, 'opening', s.opening, 'closing', s.closing,
        'line_count', s.line_count, 'new_count', s.new_count, 'in_total', s.in_total, 'out_total', s.out_total, 'by', s.uploaded_name, 'at', s.created_at) order by s.period_to desc, s.created_at desc)
        from public.bank_statements s where s.bank_account_id = a.id), '[]'),
    'lines_open', (select count(*) from public.bank_lines l where l.bank_account_id = a.id and l.status = 'open' and l.in_amt > 0),
    'lines_open_total', (select coalesce(sum(l.in_amt), 0) from public.bank_lines l where l.bank_account_id = a.id and l.status = 'open' and l.in_amt > 0),
    'lines_out', (select count(*) from public.bank_lines l where l.bank_account_id = a.id and l.out_amt > 0),
    'covers_from', (select min(s.period_from) from public.bank_statements s where s.bank_account_id = a.id),
    'covers_to', (select max(s.period_to) from public.bank_statements s where s.bank_account_id = a.id));
end $$;

-- p_view: in_open (money in not yet matched), in_done (matched or set aside, last 90 days), out (money out, last 120 days)
create or replace function public.bank_lines_list(p_account uuid, p_view text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return coalesce((select jsonb_agg(q.z order by q.tx_date desc, q.seq desc) from (
    select jsonb_build_object('id', l.id, 'tx_date', l.tx_date, 'description', l.description, 'in_amt', l.in_amt, 'out_amt', l.out_amt, 'balance', l.balance, 'status', l.status, 'note', l.note,
        'matched_name', l.matched_name, 'charge_for', l.charge_for,
        'fee', (select coalesce(sum(c.out_amt), 0) from public.bank_lines c where c.charge_for = l.id),
        'matches', coalesce((select jsonb_agg(jsonb_build_object('payment_id', mm.payment_id, 'no', o.no, 'party', o.party_name, 'kind', pp.kind, 'amount', mm.amount, 'receipt_no', pp.receipt_no))
          from public.bank_line_matches mm join public.money_payments pp on pp.id = mm.payment_id join public.money_orders o on o.id = pp.order_id where mm.line_id = l.id), '[]')) as z, l.tx_date, l.seq
      from public.bank_lines l
     where l.bank_account_id = p_account and (
       (p_view = 'in_open' and l.status = 'open' and l.in_amt > 0)
       or (p_view = 'in_done' and l.in_amt > 0 and l.status <> 'open' and l.tx_date >= public.money_today() - 90)
       or (p_view = 'out' and l.out_amt > 0 and l.tx_date >= public.money_today() - 120))
     limit 600) q), '[]'::jsonb);
end $$;

-- match one bank line (money in) to one or more of our recorded transfers. All records of a combined transfer go together.
-- Arrived less than recorded: every record gets its share and the rest stays outstanding. More: the extra goes on the first record.
create or replace function public.bank_match(p_line uuid, p_payments uuid[]) returns text
language plpgsql security definer set search_path = public as $$
declare ln public.bank_lines; r public.money_payments; o public.money_orders; tot numeric; n int; i int := 0; amt numeric; left_ numeric; rn text; rns text := ''; ref_ text; grp uuid; fee record;
  m int; per numeric; k int; orders uuid[] := '{}'; ord uuid; bank_ text;
begin
  perform public.money_need_clearer();
  select * into ln from public.bank_lines where id = p_line for update;
  if ln.id is null or ln.status <> 'open' or ln.in_amt <= 0 then raise exception 'This bank line is not open money in'; end if;
  if coalesce(array_length(p_payments, 1), 0) = 0 then raise exception 'Choose the record this money pays'; end if;
  select coalesce(sum(amount), 0), count(*) into tot, n from public.money_payments where id = any(p_payments) and status = 'recorded' and kind <> 'refund';
  if n <> array_length(p_payments, 1) then raise exception 'One of the records is no longer waiting to be reconciled'; end if;
  if exists (select 1 from public.money_payments where id = any(p_payments) and bank_account_id is distinct from ln.bank_account_id) then raise exception 'A record was settled to another bank account'; end if;
  if exists (select 1 from public.money_payments q where q.status = 'recorded' and q.transfer_group is not null and q.transfer_group in (select transfer_group from public.money_payments where id = any(p_payments)) and not (q.id = any(p_payments))) then
    raise exception 'One transfer pays several invoices: choose all of its records together'; end if;
  if ln.tx_date < (select max(coalesce(transfer_on, paid_on)) from public.money_payments where id = any(p_payments)) then raise exception 'The money cannot arrive before the dealer sent it'; end if;
  select nickname into bank_ from public.bank_accounts where id = ln.bank_account_id;
  ref_ := 'STMT-' || to_char(ln.tx_date, 'YYMMDD') || '-' || upper(left(replace(ln.id::text, '-', ''), 6));
  if n > 1 then grp := gen_random_uuid(); end if;
  left_ := ln.in_amt;
  for r in select * from public.money_payments where id = any(p_payments) order by created_at, id for update loop
    i := i + 1;
    select * into o from public.money_orders where id = r.order_id for update;
    if n = 1 then amt := ln.in_amt;
    elsif ln.in_amt >= tot then amt := r.amount + case when i = 1 then ln.in_amt - tot else 0 end;
    elsif i = n then amt := greatest(left_, 0);
    else amt := round(ln.in_amt * r.amount / tot, 2); end if;
    left_ := left_ - amt;
    if amt <= 0 then amt := 0.01; end if;
    rn := 'R-' || lpad(nextval('public.money_receipt_seq')::text, 6, '0');
    rns := rns || case when rns = '' then '' else ', ' end || rn;
    update public.money_payments set status = 'confirmed', amount = amt, bank_ref = ref_, paid_on = ln.tx_date, cleared_on = ln.tx_date, receipt_no = rn, confirmed_at = now(), confirmed_name = public.money_who(),
      transfer_group = case when n > 1 then grp else transfer_group end where id = r.id;
    insert into public.bank_line_matches (line_id, payment_id, amount) values (ln.id, r.id, amt);
    if not (o.id = any(orders)) then orders := orders || o.id; end if;
    perform public.money_log(o.id, 'Cleared in ' || bank_ || ' on ' || to_char(ln.tx_date, 'DD Mon YYYY') || ' (bank statement): ' || r.kind || ' ' || public.money_fmt(o.currency, amt)
      || case when amt < r.amount then ' (sent ' || public.money_fmt(o.currency, r.amount) || ', ' || public.money_fmt(o.currency, r.amount - amt) || ' short)' else '' end || ', receipt ' || rn
      || case when n > 1 then ' (one transfer paying ' || n || ' invoices)' else '' end);
    perform public.money_tell_dealer(o.id, 'money', 'Payment received: ' || public.money_fmt(o.currency, amt), 'Order ' || o.no || ', receipt ' || rn);
  end loop;
  update public.bank_lines set status = 'matched', matched_on = now(), matched_name = public.money_who() where id = ln.id;
  -- the bank charge of this transfer is a cost of the car(s) it paid, shared equally
  m := coalesce(array_length(orders, 1), 0);
  for fee in select * from public.bank_lines where charge_for = ln.id and status = 'open' loop
    update public.bank_lines set status = 'matched', matched_on = now(), matched_name = public.money_who(), note = 'Charge of the transfer on ' || to_char(ln.tx_date, 'DD Mon YYYY') where id = fee.id;
    if m > 0 then
      per := trunc(fee.out_amt / m); k := 0;
      foreach ord in array orders loop
        k := k + 1;
        select * into o from public.money_orders where id = ord;
        if o.file_id is not null or o.bid_id is not null then
          insert into public.order_costs (file_id, bid_id, item_key, label, amount_jpy, status, party, note, paid_on, paid_ref)
          values (o.file_id, case when o.file_id is null then o.bid_id end, 'bank_jp', 'Bank charge (Japan)', per + case when k = 1 then fee.out_amt - per * m else 0 end, 'confirmed', bank_,
                  'Bank statement ' || to_char(fee.tx_date, 'DD Mon YYYY') || ': ' || fee.description || ', shared by ' || m || ' car' || case when m = 1 then '' else 's' end, fee.tx_date, ref_);
        end if;
      end loop;
    end if;
  end loop;
  return rns;
end $$;

-- money in that is not ours (interest, other income): set it aside with a note. It can be reopened.
create or replace function public.bank_line_mark(p_line uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  if nullif(btrim(p_note), '') is null then raise exception 'Write what this money is'; end if;
  update public.bank_lines set status = 'ignored', note = btrim(p_note), matched_on = now(), matched_name = public.money_who() where id = p_line and status = 'open';
  if not found then raise exception 'This line cannot be set aside'; end if;
end $$;
create or replace function public.bank_line_reopen(p_line uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  update public.bank_lines set status = 'open', note = null, matched_on = null, matched_name = null where id = p_line and status = 'ignored';
  if not found then raise exception 'Only a line that was set aside can be reopened'; end if;
end $$;

-- ── 3. the 128 / 126 / 129 functions with the bank account added ──
create or replace function public.settlement_record(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; o2 public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
  cur_ text; skip numeric := 0; bk uuid; sent_ numeric := (nullif(p ->> 'sent_amount', ''))::numeric;
  note_ text := nullif(btrim(p ->> 'note'), ''); grp uuid; x jsonb; xk text; xa numeric; names text := '';
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount the dealer sent'; end if;
  if kind_ is null or kind_ not in ('booking', 'deposit', 'balance', 'other', 'penalty') then raise exception 'Choose what the money is for'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the dealer transferred (not in the future)'; end if;
  cur_ := public.ap_currency(o.ap_id);
  bk := coalesce(nullif(p ->> 'bank_account_id', '')::uuid, o.bank_account_id, (select id from public.bank_accounts where is_default));
  if bk is not null and not exists (select 1 from public.bank_accounts where id = bk and active) then raise exception 'That bank account is not active'; end if;
  if nullif(p ->> 'payment_id', '') is not null then select coalesce(sum(amount), 0) into skip from public.money_payments where id = (p ->> 'payment_id')::uuid and status in ('waiting', 'recorded'); end if;
  perform public.settlement_not_twice(o.id, kind_, skip);
  if sent_ is not null and sent_ <= 0 then sent_ := null; end if;
  if ref_ is not null and exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id is distinct from (nullif(p ->> 'payment_id', ''))::uuid) then
    raise exception 'This bank reference is already used'; end if;
  if jsonb_typeof(p -> 'also') = 'array' and jsonb_array_length(p -> 'also') > 0 then grp := gen_random_uuid(); end if;

  if nullif(p ->> 'payment_id', '') is not null then
    select * into pay from public.money_payments where id = (p ->> 'payment_id')::uuid and order_id = o.id;
    if pay.id is null or pay.status <> 'waiting' then raise exception 'That slip is not waiting any more'; end if;
    if coalesce(slip_, pay.slip_path) is null then raise exception 'Keep the dealer''s slip with the payment'; end if;
    update public.money_payments set kind = kind_, amount = amt, paid_on = day_, transfer_on = day_, bank_ref = coalesce(ref_, bank_ref), note = coalesce(note_, note),
      slip_path = coalesce(slip_, slip_path), status = 'recorded', recorded_name = public.money_who(),
      sent_currency = cur_, sent_amount = sent_, transfer_group = grp, bank_account_id = bk where id = pay.id;
    id_ := pay.id; slip_ := coalesce(slip_, pay.slip_path);
  else
    if slip_ is null then raise exception 'Keep the dealer''s slip with the payment (PDF or picture)'; end if;
    insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group, bank_account_id)
    values (o.id, kind_, amt, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp, bk) returning id into id_;
  end if;
  perform public.money_log(o.id, 'Dealer transfer recorded: ' || kind_ || ' ' || public.money_fmt(o.currency, amt) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' (floating until Accounts confirm it cleared)');

  if grp is not null then
    for x in select * from jsonb_array_elements(p -> 'also') loop
      xa := (nullif(x ->> 'amount', ''))::numeric; xk := coalesce(nullif(x ->> 'kind', ''), 'balance');
      if coalesce(xa, 0) <= 0 then continue; end if;
      if xk not in ('booking', 'deposit', 'balance', 'other', 'penalty') then raise exception 'Choose what the money is for'; end if;
      select * into o2 from public.money_orders where id = (x ->> 'order_id')::uuid for update;
      if o2.id is null or o2.id = o.id then raise exception 'Choose another invoice of the same dealer'; end if;
      if o2.kind <> 'dealer' or o2.status <> 'open' then raise exception 'Invoice % cannot take a payment', o2.no; end if;
      if not ((o.ap_id is not null and o2.ap_id = o.ap_id) or (o.ap_id is null and o2.party_name = o.party_name)) then raise exception 'Invoice % belongs to another dealer', o2.no; end if;
      perform public.settlement_not_twice(o2.id, xk, 0);
      insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group, bank_account_id)
      values (o2.id, xk, xa, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp, bk);
      names := names || case when names = '' then '' else ', ' end || o2.no;
      perform public.money_log(o2.id, 'Dealer transfer recorded: ' || xk || ' ' || public.money_fmt(o2.currency, xa) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' together with ' || o.no || ' (floating until Accounts confirm it cleared)');
    end loop;
    perform public.money_log(o.id, 'The same transfer also pays: ' || names);
  end if;
  return id_;
end $$;

create or replace function public.settlement_payments(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('currency', public.ap_currency((select ap_id from public.money_orders where id = p_order)), 'order_bank', (select bank_account_id from public.money_orders where id = p_order), 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'sent_currency', p.sent_currency, 'sent_amount', p.sent_amount,
      'transfer_group', p.transfer_group, 'bank_account_id', p.bank_account_id, 'bank', (select b.nickname from public.bank_accounts b where b.id = p.bank_account_id),
      'with', coalesce((select jsonb_agg(jsonb_build_object('order_id', q.order_id, 'no', m2.no, 'kind', q.kind, 'amount', q.amount, 'status', q.status) order by m2.no)
                          from public.money_payments q join public.money_orders m2 on m2.id = q.order_id
                         where p.transfer_group is not null and q.transfer_group = p.transfer_group and q.id <> p.id), '[]'::jsonb)))
    from public.money_payments p where p.order_id = p_order), '[]'::jsonb));
end $$;

create or replace function public.clearing_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return jsonb_build_object('today', public.money_today(),
    'queue', coalesce((select jsonb_agg(w.z order by w.transfer_on, w.created_at) from (
        select jsonb_build_object('id', f.id, 'order_id', f.order_id, 'no', f.no, 'invoice_no', f.invoice_no, 'party', f.party_name, 'car', f.car, 'currency', f.currency,
          'kind', f.kind, 'amount', g.total, 'transfer_on', f.transfer_on, 'bank_ref', f.bank_ref, 'slip_path', f.slip_path, 'note', f.note, 'by', f.recorded_name,
          'bank_account_id', f.bank_account_id, 'sent_currency', f.sent_currency, 'sent_amount', f.sent_amount, 'sent_myr', f.sent_myr,
          'parts', g.parts) as z, f.transfer_on, f.created_at
        from (
          select p.*, m.no, m.invoice_no, m.party_name, m.car, m.currency, row_number() over (partition by coalesce(p.transfer_group, p.id) order by p.created_at, p.id) as rn
            from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'recorded' and p.kind <> 'refund') f
        cross join lateral (
          select sum(q.amount) as total, jsonb_agg(jsonb_build_object('order_id', q.order_id, 'no', m3.no, 'kind', q.kind, 'amount', q.amount) order by q.created_at, q.id) as parts
            from public.money_payments q join public.money_orders m3 on m3.id = q.order_id
           where q.status = 'recorded' and (q.id = f.id or (f.transfer_group is not null and q.transfer_group = f.transfer_group))) g
        where f.rn = 1) w), '[]'),
    'done', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'order_id', m.id, 'no', m.no, 'party', m.party_name, 'currency', m.currency, 'kind', p.kind, 'amount', p.amount,
        'bank_account_id', p.bank_account_id, 'transfer_on', p.transfer_on, 'cleared_on', p.cleared_on, 'receipt_no', p.receipt_no, 'bank_ref', p.bank_ref, 'slip_path', p.slip_path, 'by', p.confirmed_name) order by p.cleared_on desc, p.confirmed_at desc)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'confirmed' and p.kind <> 'refund' and p.cleared_on >= public.money_today() - 60), '[]'));
end $$;

do $$ declare f text;
begin
  foreach f in array array['bank_account_save(jsonb)', 'bank_account_default(uuid)', 'bank_account_active(uuid,boolean)', 'bank_accounts_list()', 'bank_statement_import(uuid,jsonb)', 'bank_recon_data(uuid)',
    'bank_lines_list(uuid,text)', 'bank_match(uuid,uuid[])', 'bank_line_mark(uuid,text)', 'bank_line_reopen(uuid)', 'settlement_record(uuid,jsonb)', 'settlement_payments(uuid)', 'clearing_list()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  revoke all on function public.bank_sync_default() from public, anon, authenticated;
end $$;

-- check: accounts (1 or more once the company bank is typed), defaults (expect 1), functions (expect 13)
select (select count(*) from public.bank_accounts) as accounts, (select count(*) from public.bank_accounts where is_default) as defaults,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('bank_account_save', 'bank_account_default', 'bank_account_active', 'bank_accounts_list', 'bank_statement_import', 'bank_recon_data', 'bank_lines_list', 'bank_match', 'bank_line_mark', 'bank_line_reopen', 'bank_sync_default', 'money_order_bank', 'settlement_payments')) as functions;
