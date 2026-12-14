-- 155: (a) remove the cost lines from the Excel import that repeat a line of a purchase invoice keyed in the hub (same car, same cost, same amount);
--      (b) "Road tax" is called "Automobile tax".
-- Run in the Supabase SQL Editor. Safe to run again. Removed lines are kept in order_costs_removed.
create table if not exists public.order_costs_removed (like public.order_costs);
alter table public.order_costs_removed add column if not exists removed_at timestamptz not null default now();
alter table public.order_costs_removed enable row level security;
revoke all on public.order_costs_removed from anon, authenticated;

drop table if exists pg_temp.dbl;
create temp table dbl as
with inv as (
  select o.id, o.file_id, l.kind, o.amount_jpy, row_number() over (partition by o.file_id, l.kind, o.amount_jpy order by o.id) as rn
    from public.order_costs o join public.pay_invoice_lines l on l.id = o.pay_line_id),
old as (
  -- the Excel sheet calls the auction fee "Handling fee" and the inland transport "Land transport"
  select o.id, o.file_id, k.kind, o.amount_jpy, row_number() over (partition by o.file_id, k.kind, o.amount_jpy order by o.id) as rn
    from public.order_costs o
   cross join lateral (select case o.item_key when 'handling' then 'auction_fee' when 'land_transport' then 'transport' else o.item_key end as kind) k
   where o.pay_line_id is null and o.pay_payment_id is null),
gone as (
  -- an invoice line that already replaced an imported line on an earlier run does not take a second one
  select r.file_id, case r.item_key when 'handling' then 'auction_fee' when 'land_transport' then 'transport' else r.item_key end as kind, r.amount_jpy, count(*) as n
    from public.order_costs_removed r group by 1, 2, 3)
select old.id as old_id, inv.id as keep_id
  from old join inv on inv.file_id = old.file_id and inv.kind = old.kind and inv.amount_jpy = old.amount_jpy
  left join gone on gone.file_id = old.file_id and gone.kind = old.kind and gone.amount_jpy = old.amount_jpy
 where inv.rn = old.rn + coalesce(gone.n, 0);

-- what was already recorded on the old line (tax that came back) moves to the line that stays
update public.order_costs n
   set refund_status = o.refund_status, refundable_jpy = o.refundable_jpy, refund_expected = o.refund_expected, refund_received = o.refund_received
  from dbl d join public.order_costs o on o.id = d.old_id
 where n.id = d.keep_id and o.refund_status <> 'waiting' and n.refund_status = 'waiting';

insert into public.order_costs_removed select o.*, now() from public.order_costs o where o.id in (select old_id from dbl);
delete from public.order_costs where id in (select old_id from dbl);

update public.pay_invoice_lines set label = 'Automobile tax' where kind = 'auto_tax' and label = 'Road tax';
update public.order_costs set label = 'Automobile tax' where pay_line_id is not null and label = 'Road tax';

select c.no, count(*) as removed_lines, string_agg(r.label || ' ' || r.amount_jpy::bigint, ', ' order by r.label) as what
  from public.order_costs_removed r join public.car_files c on c.id = r.file_id group by c.no order by c.no;
