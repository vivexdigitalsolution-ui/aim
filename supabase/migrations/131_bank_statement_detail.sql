-- 131: (1) one statement opened on its own page, with every line and what each line was matched to; (2) typing a reconcile by hand is switched off: money is reconciled from a bank statement only.
-- Run after 130. Safe to run twice.
create or replace function public.bank_statement_detail(p_statement uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.bank_statements;
begin
  perform public.money_need_clearer();
  select * into s from public.bank_statements where id = p_statement;
  if s.id is null then raise exception 'Statement not found'; end if;
  return jsonb_build_object(
    'statement', jsonb_build_object('id', s.id, 'bank_account_id', s.bank_account_id, 'account', (select b.nickname from public.bank_accounts b where b.id = s.bank_account_id),
      'account_no', (select b.account_no from public.bank_accounts b where b.id = s.bank_account_id), 'file_name', s.file_name, 'file_path', s.file_path, 'period_from', s.period_from, 'period_to', s.period_to,
      'opening', s.opening, 'closing', s.closing, 'line_count', s.line_count, 'new_count', s.new_count, 'in_total', s.in_total, 'out_total', s.out_total, 'by', s.uploaded_name, 'at', s.created_at),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'tx_date', l.tx_date, 'description', l.description, 'in_amt', l.in_amt, 'out_amt', l.out_amt, 'balance', l.balance,
        'status', l.status, 'note', l.note, 'charge_for', l.charge_for, 'matched_name', l.matched_name,
        'matches', coalesce((select jsonb_agg(jsonb_build_object('no', o.no, 'party', o.party_name, 'kind', pp.kind, 'amount', mm.amount, 'receipt_no', pp.receipt_no))
            from public.bank_line_matches mm join public.money_payments pp on pp.id = mm.payment_id join public.money_orders o on o.id = pp.order_id where mm.line_id = l.id), '[]'::jsonb))
        order by l.tx_date desc, l.seq desc) from public.bank_lines l where l.statement_id = s.id), '[]'::jsonb));
end $$;
revoke all on function public.bank_statement_detail(uuid) from public, anon;
grant execute on function public.bank_statement_detail(uuid) to authenticated;
-- money is reconciled from a bank statement only (bank_match). Typing a date and amount by hand is switched off.
create or replace function public.settlement_clear(p_payment uuid, p_cleared_on date, p_amount numeric, p_bank_ref text) returns text
language plpgsql security definer set search_path = public as $
begin
  perform public.money_need_clearer();
  raise exception 'Money is reconciled from a bank statement. Upload the statement in Bank reconciliation and match it there.';
end $;
revoke all on function public.settlement_clear(uuid, date, numeric, text) from public, anon;
grant execute on function public.settlement_clear(uuid, date, numeric, text) to authenticated;

select count(*) as functions from pg_proc where pronamespace = 'public'::regnamespace and proname = 'bank_statement_detail';
