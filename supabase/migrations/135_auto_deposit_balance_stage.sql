-- 135: when money clears in our bank, the car's Deposit and Balance steps are marked done by themselves.
-- Deposit step ('deposit_paid') once the confirmed money covers the deposit; Balance step ('paid') once it covers the whole invoice.
-- Same record staff tick by hand (order_updates), so the dealer is told as usual. A step already marked is left alone.
-- Also catches up the cars already paid (like JP-0002 and JP-0003). Run after 134. Safe to run twice.

create or replace function public.order_sync_stages(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; c jsonb; total numeric; net numeric; dep numeric;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null or o.kind <> 'dealer' or o.file_id is null or o.status in ('cancelled', 'resold') then return; end if;
  c := public.money_calc(p_order);
  total := coalesce((c ->> 'total')::numeric, 0); net := coalesce((c ->> 'net')::numeric, 0); dep := coalesce((c ->> 'deposit')::numeric, 0);
  if dep > 0 and net >= dep and not exists (select 1 from public.order_updates u where u.file_id = o.file_id and u.stage = 'deposit_paid') then
    insert into public.order_updates (file_id, stage, note) values (o.file_id, 'deposit_paid', 'Deposit cleared in our bank');
  end if;
  if total > 0 and net >= total and not exists (select 1 from public.order_updates u where u.file_id = o.file_id and u.stage = 'paid') then
    insert into public.order_updates (file_id, stage, note) values (o.file_id, 'paid', 'Full payment cleared in our bank');
  end if;
end $$;
revoke all on function public.order_sync_stages(uuid) from public, anon, authenticated;

create or replace function public.money_payments_sync_stages() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'confirmed' and new.kind not in ('refund', 'penalty') then perform public.order_sync_stages(new.order_id); end if;
  return null;
end $$;
drop trigger if exists money_payments_sync_stages_trg on public.money_payments;
create trigger money_payments_sync_stages_trg after insert or update of status on public.money_payments
  for each row execute function public.money_payments_sync_stages();

-- catch up cars already paid
select public.order_sync_stages(o.id) from public.money_orders o where o.kind = 'dealer' and o.file_id is not null
  and exists (select 1 from public.money_payments p where p.order_id = o.id and p.status = 'confirmed');

select f.id, (select string_agg(u.stage, ', ') from public.order_updates u where u.file_id = f.id and u.stage in ('deposit_paid', 'paid')) as steps_marked
  from public.car_files f where exists (select 1 from public.money_orders o where o.file_id = f.id);
