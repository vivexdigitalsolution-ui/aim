-- 133: settlement starts from the money the dealer sent, then says which invoices it pays.
--  * dealer_transfers : one row per transfer (dealer, date, bank account, yen amount, amount in the dealer's currency, slip, reference)
--  * money_payments.transfer_id : the invoice lines that this transfer pays (several invoices, deposit / balance / other / penalty)
--  * a transfer can be saved with a part not yet assigned to an invoice; that part is listed (settlement_unassigned) and assigned later (settlement_assign)
--  * a transfer with an unassigned part cannot be reconciled with the bank statement until all of it is assigned
-- Run after 132. Safe to run twice.

create table if not exists public.dealer_transfers (
  id uuid primary key default gen_random_uuid(),
  ap_id uuid references public.profiles(id) on delete set null,
  party_name text not null,
  transfer_on date not null,
  bank_account_id uuid references public.bank_accounts(id),
  amount numeric not null check (amount > 0),
  sent_currency text,
  sent_amount numeric check (sent_amount is null or sent_amount > 0),
  bank_ref text,
  slip_path text not null,
  note text,
  recorded_name text,
  created_at timestamptz not null default now()
);
alter table public.dealer_transfers enable row level security;
alter table public.money_payments add column if not exists transfer_id uuid references public.dealer_transfers(id);
create index if not exists money_payments_transfer_idx on public.money_payments (transfer_id);

-- adds invoice lines to a transfer: [{order_id, kind, amount}]. Returns the amount added. Used by settlement_new and settlement_assign.
create or replace function public.settlement_add_lines(p_transfer uuid, p_lines jsonb) returns numeric
language plpgsql security definer set search_path = public as $$
declare t public.dealer_transfers; x jsonb; o public.money_orders; k text; a numeric; added numeric := 0; have numeric; names text := '';
begin
  select * into t from public.dealer_transfers where id = p_transfer for update;
  if t.id is null then raise exception 'Transfer not found'; end if;
  select coalesce(sum(amount), 0) into have from public.money_payments where transfer_id = t.id and status <> 'void';
  if jsonb_typeof(p_lines) = 'array' then
    for x in select * from jsonb_array_elements(p_lines) loop
      a := (nullif(x ->> 'amount', ''))::numeric; k := coalesce(nullif(x ->> 'kind', ''), 'balance');
      if coalesce(a, 0) <= 0 then continue; end if;
      if k not in ('deposit', 'balance', 'other', 'penalty') then raise exception 'Choose what the money is for'; end if;
      select * into o from public.money_orders where id = (x ->> 'order_id')::uuid for update;
      if o.id is null then raise exception 'Invoice not found'; end if;
      if o.kind <> 'dealer' or o.status <> 'open' then raise exception 'Invoice % cannot take a payment', o.no; end if;
      if not ((t.ap_id is not null and o.ap_id = t.ap_id) or (t.ap_id is null and o.party_name = t.party_name)) then raise exception 'Invoice % belongs to another dealer', o.no; end if;
      perform public.settlement_not_twice(o.id, k, 0);
      have := have + a; added := added + a;
      if have > t.amount then raise exception 'The invoices add up to more than the transfer'; end if;
      insert into public.money_payments (order_id, kind, amount, status, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group, transfer_id, bank_account_id)
      values (o.id, k, a, 'recorded', t.transfer_on, t.transfer_on, t.bank_ref, t.note, t.slip_path, public.money_who(), t.sent_currency, t.sent_amount, t.id, t.id, t.bank_account_id);
      names := names || case when names = '' then '' else ', ' end || o.no;
      perform public.money_log(o.id, 'Dealer transfer recorded: ' || k || ' ' || public.money_fmt(o.currency, a) || ', sent ' || to_char(t.transfer_on, 'DD Mon YYYY') || ' (floating until Accounts confirm it cleared)');
    end loop;
  end if;
  return added;
end $$;

-- p: {ap_id | party_name, transfer_on, bank_account_id, amount, sent_amount, bank_ref, slip_path, note, lines:[{order_id,kind,amount}]}
create or replace function public.settlement_new(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare t_id uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); sent_ numeric := (nullif(p ->> 'sent_amount', ''))::numeric; ap_ uuid := (nullif(p ->> 'ap_id', ''))::uuid;
  party_ text := nullif(btrim(p ->> 'party_name'), ''); bk uuid; cur_ text;
begin
  perform public.money_need_staff();
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount the dealer sent'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the dealer transferred (not in the future)'; end if;
  if slip_ is null then raise exception 'Keep the dealer''s slip with the transfer (PDF or picture)'; end if;
  if ap_ is null and party_ is null then raise exception 'Choose the dealer'; end if;
  if ap_ is not null and party_ is null then select coalesce(nullif(btrim(company_name), ''), contact_name) into party_ from public.profiles where id = ap_; end if;
  if party_ is null then raise exception 'Choose the dealer'; end if;
  if sent_ is not null and sent_ <= 0 then sent_ := null; end if;
  bk := coalesce(nullif(p ->> 'bank_account_id', '')::uuid, (select id from public.bank_accounts where is_default));
  if bk is not null and not exists (select 1 from public.bank_accounts where id = bk and active) then raise exception 'That bank account is not active'; end if;
  if ref_ is not null and (exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed'))
                           or exists (select 1 from public.dealer_transfers where upper(btrim(bank_ref)) = upper(ref_))) then
    raise exception 'This bank reference is already used'; end if;
  cur_ := public.ap_currency(ap_);
  insert into public.dealer_transfers (ap_id, party_name, transfer_on, bank_account_id, amount, sent_currency, sent_amount, bank_ref, slip_path, note, recorded_name)
  values (ap_, party_, day_, bk, amt, cur_, sent_, ref_, slip_, nullif(btrim(p ->> 'note'), ''), public.money_who()) returning id into t_id;
  perform public.settlement_add_lines(t_id, p -> 'lines');
  return t_id;
end $$;

create or replace function public.settlement_assign(p_transfer uuid, p_lines jsonb) returns numeric
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return public.settlement_add_lines(p_transfer, p_lines);
end $$;

-- transfers that still have a part not assigned to an invoice
create or replace function public.settlement_unassigned() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'ap_id', t.ap_id, 'party', t.party_name, 'transfer_on', t.transfer_on, 'amount', t.amount, 'assigned', a.sum_,
      'remaining', t.amount - a.sum_, 'bank_account_id', t.bank_account_id, 'bank', (select b.nickname from public.bank_accounts b where b.id = t.bank_account_id),
      'bank_ref', t.bank_ref, 'slip_path', t.slip_path, 'sent_currency', t.sent_currency, 'sent_amount', t.sent_amount, 'by', t.recorded_name) order by t.transfer_on, t.created_at)
    from public.dealer_transfers t
    cross join lateral (select coalesce(sum(p.amount), 0) as sum_ from public.money_payments p where p.transfer_id = t.id and p.status <> 'void') a
    where t.amount - a.sum_ > 0), '[]'::jsonb);
end $$;

-- a transfer with an unassigned part cannot be confirmed (reconciled) yet
create or replace function public.money_transfer_assigned() returns trigger language plpgsql as $$
declare t public.dealer_transfers; got numeric;
begin
  if new.transfer_id is not null and new.status = 'confirmed' and old.status is distinct from 'confirmed' then
    select * into t from public.dealer_transfers where id = new.transfer_id;
    select coalesce(sum(amount), 0) into got from public.money_payments where transfer_id = new.transfer_id and status <> 'void';
    if t.id is not null and t.amount - got > 0 then
      raise exception 'The transfer from % still has ¥% not assigned to an invoice. Assign it in Settlement first.', t.party_name, to_char(t.amount - got, 'FM999,999,999,990');
    end if;
  end if;
  return new;
end $$;
drop trigger if exists money_transfer_assigned on public.money_payments;
create trigger money_transfer_assigned before update on public.money_payments for each row execute function public.money_transfer_assigned();

do $$ declare f text;
begin
  foreach f in array array['settlement_new(jsonb)', 'settlement_assign(uuid,jsonb)', 'settlement_unassigned()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  revoke all on function public.settlement_add_lines(uuid, jsonb) from public, anon, authenticated;
end $$;

select (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('settlement_new', 'settlement_assign', 'settlement_unassigned', 'settlement_add_lines')) as functions_should_be_4,
       (select count(*) from information_schema.tables where table_schema = 'public' and table_name = 'dealer_transfers') as table_should_be_1;
