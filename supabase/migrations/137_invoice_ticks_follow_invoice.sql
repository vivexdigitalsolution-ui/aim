-- 137: the checks of the Invoice step on the car file are ticked by the system, not by hand.
--   invoice.company : an invoice exists for the car (it is made out to the dealer's company)
--   invoice.issued  : the invoice is issued
-- Same ticks the to-do list and the pipeline read. Run after 136. Safe to run twice.

create or replace function public.invoice_ticks_sync(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; fid uuid; r int;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null or o.kind <> 'dealer' then return; end if;
  select c.id, c.round into fid, r from public.car_files c where c.id = o.file_id or (o.bid_id is not null and c.bid_id = o.bid_id) limit 1;
  if fid is null then return; end if;
  if o.status <> 'cancelled' then insert into public.car_task_ticks (file_id, round, task) values (fid, r, 'invoice.company') on conflict do nothing;
  else delete from public.car_task_ticks where file_id = fid and round = r and task = 'invoice.company'; end if;
  if o.invoiced_on is not null and o.status <> 'cancelled' then insert into public.car_task_ticks (file_id, round, task) values (fid, r, 'invoice.issued') on conflict do nothing;
  else delete from public.car_task_ticks where file_id = fid and round = r and task = 'invoice.issued'; end if;
end $$;
revoke all on function public.invoice_ticks_sync(uuid) from public, anon, authenticated;

create or replace function public.invoice_ticks_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.invoice_ticks_sync(new.id);
  return null;
end $$;
revoke all on function public.invoice_ticks_trg() from public, anon, authenticated;
drop trigger if exists money_orders_ticks_trg on public.money_orders;
create trigger money_orders_ticks_trg after insert or update of invoiced_on, status, file_id on public.money_orders for each row execute function public.invoice_ticks_trg();

-- the cars already invoiced
select public.invoice_ticks_sync(id) from public.money_orders where kind = 'dealer';

select (select count(*) from public.car_task_ticks where task = 'invoice.issued') as cars_with_issued_invoice;
