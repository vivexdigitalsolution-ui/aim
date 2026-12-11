-- 134: fixes "duplicate key value violates unique constraint money_payments_ref_uq" when a bank line is reconciled to a transfer that pays several invoices.
-- The records of one transfer share one bank reference. The old index (reference + transfer) made the second record of the same transfer collide with the first.
-- Now a reference is unique per transfer, invoice and kind; a reference used by two different transfers is still refused by the settlement functions.
-- Run after 133 (or on its own). Safe to run twice.

drop index if exists public.money_payments_ref_uq;
create unique index money_payments_ref_uq on public.money_payments (upper(btrim(bank_ref)), coalesce(transfer_group, id), order_id, kind)
  where status in ('recorded', 'confirmed') and btrim(coalesce(bank_ref, '')) <> '';

select count(*) as index_should_be_1 from pg_indexes where schemaname = 'public' and indexname = 'money_payments_ref_uq';
