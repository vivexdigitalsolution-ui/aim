-- 129: Bank reconciliation page: fix the list (it failed with: missing FROM-clause entry for table z) and keep 60 days of reconciled lines.
-- clearing_list is the 126 version with the fix. Run after 128. Safe to run twice.

create or replace function public.clearing_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_clearer();
  return jsonb_build_object('today', public.money_today(),
    'queue', coalesce((select jsonb_agg(w.z order by w.transfer_on, w.created_at) from (
        select jsonb_build_object('id', f.id, 'order_id', f.order_id, 'no', f.no, 'invoice_no', f.invoice_no, 'party', f.party_name, 'car', f.car, 'currency', f.currency,
          'kind', f.kind, 'amount', g.total, 'transfer_on', f.transfer_on, 'bank_ref', f.bank_ref, 'slip_path', f.slip_path, 'note', f.note, 'by', f.recorded_name,
          'sent_currency', f.sent_currency, 'sent_amount', f.sent_amount, 'sent_myr', f.sent_myr,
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
        'transfer_on', p.transfer_on, 'cleared_on', p.cleared_on, 'receipt_no', p.receipt_no, 'bank_ref', p.bank_ref, 'slip_path', p.slip_path, 'by', p.confirmed_name) order by p.cleared_on desc, p.confirmed_at desc)
        from public.money_payments p join public.money_orders m on m.id = p.order_id where p.status = 'confirmed' and p.kind <> 'refund' and p.cleared_on >= public.money_today() - 60), '[]'));
end $$;

select count(*) as functions from pg_proc where pronamespace = 'public'::regnamespace and proname = 'clearing_list'; -- expect 1
