-- 147: Car progress step 3 ("Won") now stays until the supplier's purchase invoice is keyed in. The car file remembers when that happened (purchased_at),
-- kept by triggers on the purchase invoice lines and invoices, so every list sees the same answer. Also pay_car_invoices tells which kinds of line the car has.
-- Run after 146. Safe to run twice.
alter table public.car_files add column if not exists purchased_at timestamptz;

create or replace function public.pay_sync_purchased(p_file uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_file is null then return; end if;
  if exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = p_file) then
    update public.car_files set purchased_at = coalesce(purchased_at, now()) where id = p_file and purchased_at is null;
  else
    update public.car_files set purchased_at = null where id = p_file and purchased_at is not null;
  end if;
end $$;

create or replace function public.pay_lines_purchased_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then perform public.pay_sync_purchased(old.file_id); end if;
  if tg_op in ('INSERT', 'UPDATE') then perform public.pay_sync_purchased(new.file_id); end if;
  return null;
end $$;
drop trigger if exists pay_lines_purchased on public.pay_invoice_lines;
create trigger pay_lines_purchased after insert or update or delete on public.pay_invoice_lines for each row execute function public.pay_lines_purchased_trg();

create or replace function public.pay_inv_purchased_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare f uuid;
begin
  for f in select distinct file_id from public.pay_invoice_lines where invoice_id = new.id loop perform public.pay_sync_purchased(f); end loop;
  return null;
end $$;
drop trigger if exists pay_inv_purchased on public.pay_invoices;
create trigger pay_inv_purchased after update of status on public.pay_invoices for each row execute function public.pay_inv_purchased_trg();

-- cars that already have an invoice
update public.car_files c set purchased_at = coalesce(c.purchased_at, now())
 where exists (select 1 from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' where l.file_id = c.id);

-- the car's purchase invoices, now with the kinds of line the car has on them (transport = the Japan inland transfer)
create or replace function public.pay_car_invoices(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'invoice_no', i.invoice_no, 'payee', y.name, 'total', i.total_jpy, 'due_date', i.due_date,
      'cleared', (select cleared from public.pay_inv_paid(i.id)), 'floating', (select floating from public.pay_inv_paid(i.id)),
      'car_total', (select sum(l.amount_jpy + l.tax_jpy) from public.pay_invoice_lines l where l.invoice_id = i.id and l.file_id = p_file),
      'kinds', (select coalesce(jsonb_agg(distinct l.kind), '[]'::jsonb) from public.pay_invoice_lines l where l.invoice_id = i.id and l.file_id = p_file)) order by i.invoice_date desc)
    from public.pay_invoices i join public.pay_payees y on y.id = i.payee_id
   where i.status = 'open' and exists (select 1 from public.pay_invoice_lines l where l.invoice_id = i.id and l.file_id = p_file)), '[]'::jsonb);
end $$;
revoke all on function public.pay_car_invoices(uuid) from public, anon;
grant execute on function public.pay_car_invoices(uuid) to authenticated;
notify pgrst, 'reload schema';
select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'car_files' and column_name = 'purchased_at') as purchase_done_ready;
