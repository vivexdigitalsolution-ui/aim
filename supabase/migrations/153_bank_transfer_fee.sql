-- 153: the bank charge of one transfer is saved on our bank account, and Record a payment fills it in.
-- Run in the Supabase SQL Editor. Safe to run again.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'bank_accounts' and column_name = 'fee_jpy') then
    alter table public.bank_accounts add column fee_jpy numeric(10,0) not null default 0 check (fee_jpy >= 0);
    update public.bank_accounts set fee_jpy = 100 where is_default and currency = 'JPY';   -- the main account: ¥100 a transfer
  end if;
end $$;

create or replace function public.bank_account_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := nullif(p ->> 'id', '')::uuid; nick text := nullif(btrim(p ->> 'nickname'), ''); no_ text := nullif(btrim(p ->> 'account_no'), '');
  br text := nullif(btrim(p ->> 'branch_code'), ''); cur text := upper(coalesce(nullif(btrim(p ->> 'currency'), ''), 'JPY')); isdef boolean;
  fee numeric := coalesce((nullif(p ->> 'fee_jpy', ''))::numeric, 0);
begin
  perform public.money_need_admin();
  if nick is null then raise exception 'Give the account a nickname'; end if;
  if no_ is null then raise exception 'Enter the account number'; end if;
  if not exists (select 1 from public.currencies where code = cur) then raise exception 'Unknown currency %', cur; end if;
  if exists (select 1 from public.bank_accounts where lower(btrim(nickname)) = lower(nick) and id is distinct from id_) then raise exception 'Another account already has this nickname'; end if;
  if exists (select 1 from public.bank_accounts where account_no = no_ and coalesce(branch_code, '') = coalesce(br, '') and id is distinct from id_) then raise exception 'This account is already in the list'; end if;
  if fee < 0 or fee <> trunc(fee) then raise exception 'The bank charge must be a whole number of yen, 0 or more'; end if;
  if id_ is null then
    insert into public.bank_accounts (nickname, bank_name, account_no, branch_code, swift, beneficiary, bank_address, beneficiary_address, currency, is_default, fee_jpy)
    values (nick, nullif(btrim(p ->> 'bank_name'), ''), no_, br, nullif(btrim(p ->> 'swift'), ''), nullif(btrim(p ->> 'beneficiary'), ''), nullif(btrim(p ->> 'bank_address'), ''),
            nullif(btrim(p ->> 'beneficiary_address'), ''), cur, not exists (select 1 from public.bank_accounts), fee) returning id, is_default into id_, isdef;
  else
    update public.bank_accounts set nickname = nick, bank_name = nullif(btrim(p ->> 'bank_name'), ''), account_no = no_, branch_code = br, swift = nullif(btrim(p ->> 'swift'), ''),
      beneficiary = nullif(btrim(p ->> 'beneficiary'), ''), bank_address = nullif(btrim(p ->> 'bank_address'), ''), beneficiary_address = nullif(btrim(p ->> 'beneficiary_address'), ''), currency = cur, fee_jpy = case when p ? 'fee_jpy' then fee else fee_jpy end
     where id = id_ returning is_default into isdef;
    if not found then raise exception 'Account not found'; end if;
  end if;
  if isdef then perform public.bank_sync_default(); end if;
  return id_;
end $$;

create or replace function public.bank_accounts_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'nickname', a.nickname, 'bank_name', a.bank_name, 'account_no', a.account_no, 'branch_code', a.branch_code, 'swift', a.swift,
      'beneficiary', a.beneficiary, 'bank_address', a.bank_address, 'beneficiary_address', a.beneficiary_address, 'currency', a.currency, 'fee_jpy', a.fee_jpy, 'is_default', a.is_default, 'active', a.active,
      'waiting_n', (select count(*) from public.money_payments p where p.bank_account_id = a.id and p.status = 'recorded' and p.kind <> 'refund'),
      'waiting_total', (select coalesce(sum(p.amount), 0) from public.money_payments p where p.bank_account_id = a.id and p.status = 'recorded' and p.kind <> 'refund'),
      'open_lines', (select count(*) from public.bank_lines l where l.bank_account_id = a.id and l.status = 'open' and l.in_amt > 0),
      'last_statement_to', (select max(s.period_to) from public.bank_statements s where s.bank_account_id = a.id)) order by a.is_default desc, a.active desc, a.nickname) from public.bank_accounts a), '[]'::jsonb);
end $$;

select nickname, is_default, fee_jpy from public.bank_accounts order by is_default desc, nickname;
