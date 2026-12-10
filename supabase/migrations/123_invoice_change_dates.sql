-- 123: an admin can change the dates of an issued dealer invoice (wrong invoice date, due dates far from the terms).
-- The invoice number stays; the change is logged and the dealer is told.
create or replace function public.money_invoice_redate(p_id uuid, p_date date, p_deposit_due date, p_balance_due date) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; today date := public.money_today(); bal date;
begin
  if not public.is_admin() then raise exception 'Only an admin can change the dates of an issued invoice'; end if;
  select * into o from public.money_orders where id = p_id for update;
  if o.id is null or o.kind <> 'dealer' then raise exception 'Only a dealer order has this invoice'; end if;
  if o.invoiced_on is null then raise exception 'The invoice is not issued yet'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if p_date is null or p_deposit_due is null then raise exception 'Give the invoice date and the deposit due date'; end if;
  if p_date > today then raise exception 'The invoice date cannot be in the future'; end if;
  if p_date < today - 800 then raise exception 'The invoice date is too far back'; end if;
  if p_deposit_due < p_date then raise exception 'The deposit cannot be due before the invoice date'; end if;
  bal := case when o.dep_value >= 100 then p_deposit_due else coalesce(p_balance_due, o.balance_due) end;
  if bal is not null and bal < p_date then raise exception 'The balance cannot be due before the invoice date'; end if;
  update public.money_orders set invoiced_on = p_date, deposit_due = p_deposit_due, balance_due = bal where id = o.id;
  perform public.money_log(o.id, 'Invoice ' || o.invoice_no || ' dates changed: dated ' || to_char(p_date, 'DD Mon YYYY')
    || ', deposit due ' || to_char(p_deposit_due, 'DD Mon YYYY') || coalesce(', balance due ' || to_char(bal, 'DD Mon YYYY'), ''));
  perform public.money_tell_dealer(o.id, 'money', 'Invoice ' || o.invoice_no || ' dates changed: ' || o.car,
    'Deposit due ' || to_char(p_deposit_due, 'DD Mon YYYY') || coalesce(', balance due ' || to_char(bal, 'DD Mon YYYY'), '') || '.');
end $$;

revoke all on function public.money_invoice_redate(uuid, date, date, date) from public, anon;
grant execute on function public.money_invoice_redate(uuid, date, date, date) to authenticated;

-- check: 1 row = the function exists
select count(*) as redate_function from pg_proc where pronamespace = 'public'::regnamespace and proname = 'money_invoice_redate';
