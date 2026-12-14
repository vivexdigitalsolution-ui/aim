-- 156: the car's Costs tab is view only; costs come from purchase invoices.
--  - a cost from an invoice is paid to the venue (USS Yokohama), not only the company (USS)
--  - it replaces the estimate or Excel line of the same cost, so nothing is counted twice (void or edit gives the old line back)
--  - the consumption tax on the car price is saved as a refundable cost
--  - when the bank matches the payment of a car price invoice, the car price is marked paid
--  - editing an invoice keeps "tax came back" and paid dates
-- Run in the Supabase SQL Editor after 155. Safe to run again.
create table if not exists public.order_costs_removed (like public.order_costs);
alter table public.order_costs_removed add column if not exists removed_at timestamptz not null default now();
alter table public.order_costs_removed add column if not exists removed_by_invoice uuid;
alter table public.order_costs_removed enable row level security;
revoke all on public.order_costs_removed from anon, authenticated;

-- the cost line of one invoice line, and the old line it replaces
create or replace function public.pay_line_costs(p_line uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l record; k text; lab text; amt numeric; refamt numeric; new_id uuid; house text; ids uuid[]; one uuid; old public.order_costs;
begin
  select pl.file_id, pl.kind, pl.label, pl.amount_jpy, pl.tax_jpy, pl.refundable, i.id as inv, i.due_date, coalesce(v.name, y.name) as party into l
    from public.pay_invoice_lines pl join public.pay_invoices i on i.id = pl.invoice_id join public.pay_payees y on y.id = i.payee_id left join public.pay_venues v on v.id = i.venue_id
   where pl.id = p_line;
  if l.file_id is null then return; end if;
  if l.kind = 'car_price' then      -- the price itself is the winning price on the car; its tax comes back after export
    k := 'sst'; lab := 'Consumption tax (car price)'; amt := l.tax_jpy; refamt := l.tax_jpy;
  else
    amt := l.amount_jpy + l.tax_jpy; refamt := case when l.refundable then amt else 0 end; lab := l.label;
    k := case l.kind when 'transport' then 'land_transport' else l.kind end;
  end if;
  if coalesce(amt, 0) <= 0 then return; end if;
  if not exists (select 1 from public.cost_items where key = k) then k := null; end if;
  insert into public.order_costs (file_id, item_key, label, amount_jpy, refundable_jpy, status, party, due_on, pay_line_id)
    values (l.file_id, k, lab, amt, refamt, 'confirmed', l.party, l.due_date, p_line) returning id into new_id;
  if k is null then return; end if;
  select lower(btrim(coalesce(auction_house, ''))) into house from public.car_files where id = l.file_id;
  -- old lines of the same cost. The Excel sheet calls the auction fee "Handling fee", paid to the auction house
  select array_agg(o.id) into ids from public.order_costs o
   where o.file_id = l.file_id and o.pay_line_id is null and o.pay_payment_id is null
     and ((o.item_key = k and not (k = 'handling' and lower(btrim(coalesce(o.party, ''))) = house))
       or (k = 'auction_fee' and o.item_key = 'handling' and lower(btrim(coalesce(o.party, ''))) = house));
  if ids is null then return; end if;
  -- every estimate of this cost goes; of the others only the one with the same amount, or the only one there is
  select id into one from public.order_costs where id = any(ids) and status <> 'estimate' and amount_jpy = amt order by id limit 1;
  if one is null and (select count(*) from public.order_costs where id = any(ids) and status <> 'estimate') = 1 then
    select id into one from public.order_costs where id = any(ids) and status <> 'estimate'; end if;
  for old in select * from public.order_costs where id = any(ids) and (status = 'estimate' or id = one) loop
    update public.order_costs set
        refund_status = case when old.refund_status <> 'waiting' then old.refund_status else refund_status end,
        refundable_jpy = case when old.refund_status <> 'waiting' then old.refundable_jpy else refundable_jpy end,
        refund_expected = coalesce(old.refund_expected, refund_expected), refund_received = coalesce(old.refund_received, refund_received),
        paid_on = coalesce(old.paid_on, paid_on), paid_ref = coalesce(old.paid_ref, paid_ref)
      where id = new_id;
    insert into public.order_costs_removed
      select * from jsonb_populate_record(null::public.order_costs_removed, to_jsonb(old) || jsonb_build_object('removed_at', now(), 'removed_by_invoice', l.inv));
    delete from public.order_costs where id = old.id;
  end loop;
end $$;

-- an invoice voided or edited: give back the lines it had replaced
create or replace function public.pay_costs_restore(p_invoice uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.order_costs
    select (jsonb_populate_record(null::public.order_costs, to_jsonb(r))).* from public.order_costs_removed r
     where r.removed_by_invoice = p_invoice and exists (select 1 from public.car_files c where c.id = r.file_id)
    on conflict (id) do nothing;
  delete from public.order_costs_removed where removed_by_invoice = p_invoice;
end $$;
revoke all on function public.pay_line_costs(uuid), public.pay_costs_restore(uuid) from public, anon, authenticated;

create or replace function public.pay_invoice_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := (nullif(p ->> 'id', ''))::uuid; pid uuid := (nullif(p ->> 'payee_id', ''))::uuid; vid uuid := (nullif(p ->> 'venue_id', ''))::uuid;
  idate date := (nullif(p ->> 'invoice_date', ''))::date; sdate date := (nullif(p ->> 'sale_date', ''))::date; ddate date := (nullif(p ->> 'due_date', ''))::date;
  chk numeric := (nullif(p ->> 'check_total', ''))::numeric; tot numeric := 0; l jsonb; i int := 0; lid uuid; amt numeric; tx numeric; fid uuid; k text; lab text; ref boolean; pname text; keep jsonb;
begin
  perform public.money_need_staff();
  select name into pname from public.pay_payees where id = pid;
  if pname is null then raise exception 'Choose who the invoice is from'; end if;
  if idate is null then raise exception 'Enter the invoice date'; end if;
  if vid is not null and not exists (select 1 from public.pay_venues where id = vid and payee_id = pid) then raise exception 'That venue does not belong to this payee'; end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then raise exception 'Add at least one line'; end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    amt := coalesce((nullif(l ->> 'amount', ''))::numeric, 0); tx := coalesce((nullif(l ->> 'tax', ''))::numeric, 0);
    if amt < 0 or tx < 0 then raise exception 'Amounts cannot be negative'; end if;
    tot := tot + amt + tx;
  end loop;
  if chk is not null and chk <> tot then raise exception 'The lines add up to % but the invoice total you typed is %', tot, chk; end if;
  if ddate is null then ddate := public.pay_due(pid, vid, sdate, idate); end if;
  if id_ is null then
    insert into public.pay_invoices (no, payee_id, venue_id, invoice_no, invoice_date, sale_date, due_date, bank_id, total_jpy, note)
      values (public.pay_invoice_no(), pid, vid, nullif(btrim(p ->> 'invoice_no'), ''), idate, sdate, ddate, (nullif(p ->> 'bank_id', ''))::uuid, tot, nullif(btrim(p ->> 'note'), '')) returning id into id_;
  else
    if not exists (select 1 from public.pay_invoices where id = id_ and status = 'open') then raise exception 'This invoice is void or not found'; end if;
    -- what was recorded on the cost lines since (tax came back, paid) stays with them
    select jsonb_agg(to_jsonb(o)) into keep from public.order_costs o
     where o.pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_) and (o.refund_status <> 'waiting' or o.paid_on is not null or o.refund_expected is not null);
    delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_);
    delete from public.pay_invoice_lines where invoice_id = id_;
    perform public.pay_costs_restore(id_);
    update public.pay_invoices set payee_id = pid, venue_id = vid, invoice_no = nullif(btrim(p ->> 'invoice_no'), ''), invoice_date = idate, sale_date = sdate, due_date = ddate,
      bank_id = (nullif(p ->> 'bank_id', ''))::uuid, total_jpy = tot, note = nullif(btrim(p ->> 'note'), ''), updated_at = now() where id = id_;
  end if;
  for l in select * from jsonb_array_elements(p -> 'lines') loop
    i := i + 1; fid := (nullif(l ->> 'file_id', ''))::uuid; k := coalesce(nullif(l ->> 'kind', ''), 'other'); ref := coalesce((l ->> 'refundable')::boolean, false);
    amt := coalesce((nullif(l ->> 'amount', ''))::numeric, 0); tx := coalesce((nullif(l ->> 'tax', ''))::numeric, 0);
    lab := coalesce(nullif(btrim(l ->> 'label'), ''), k);
    insert into public.pay_invoice_lines (invoice_id, file_id, kind, label, amount_jpy, tax_jpy, refundable, sort) values (id_, fid, k, lab, amt, tx, ref, i) returning id into lid;
    perform public.pay_line_costs(lid);
  end loop;
  if keep is not null then
    update public.order_costs o
       set refund_status = x.refund_status, refundable_jpy = case when x.refund_status <> 'waiting' then x.refundable_jpy else o.refundable_jpy end,
           refund_expected = x.refund_expected, refund_received = x.refund_received, paid_on = coalesce(x.paid_on, o.paid_on), paid_ref = coalesce(x.paid_ref, o.paid_ref)
      from jsonb_populate_recordset(null::public.order_costs, keep) x
     where o.pay_line_id in (select id from public.pay_invoice_lines where invoice_id = id_) and o.file_id = x.file_id and coalesce(o.item_key, o.label) = coalesce(x.item_key, x.label);
  end if;
  return id_;
end $$;

create or replace function public.pay_invoice_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  if exists (select 1 from public.pay_payment_lines l join public.pay_payments p on p.id = l.payment_id where l.invoice_id = p_id and p.status <> 'void') then
    raise exception 'A payment is recorded against this invoice. Void that payment first.'; end if;
  delete from public.order_costs where pay_line_id in (select id from public.pay_invoice_lines where invoice_id = p_id);
  perform public.pay_costs_restore(p_id);
  update public.pay_invoices set status = 'void', updated_at = now() where id = p_id;
end $$;

-- the bank matched a payment: a car price invoice paid in full marks the car price paid; undoing the match takes it back
create or replace function public.pay_car_paid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'cleared' and old.status <> 'cleared' then
    update public.car_files c set auction_paid_on = new.cleared_on, auction_ref = coalesce(new.reference, 'STMT')
     where c.auction_paid_on is null and c.result = 'won' and c.id in (
       select l.file_id from public.pay_payment_lines pl join public.pay_invoices i on i.id = pl.invoice_id join public.pay_invoice_lines l on l.invoice_id = i.id
        where pl.payment_id = new.id and l.kind = 'car_price' and (select cleared from public.pay_inv_paid(i.id)) >= i.total_jpy);
  elsif old.status = 'cleared' and new.status <> 'cleared' then
    update public.car_files c set auction_paid_on = null, auction_ref = null
     where c.auction_paid_on = old.cleared_on and c.auction_ref = coalesce(old.reference, 'STMT') and c.id in (
       select l.file_id from public.pay_payment_lines pl join public.pay_invoice_lines l on l.invoice_id = pl.invoice_id where pl.payment_id = old.id and l.kind = 'car_price');
  end if;
  return new;
end $$;
drop trigger if exists pay_car_paid on public.pay_payments;
create trigger pay_car_paid after update of status on public.pay_payments for each row execute function public.pay_car_paid();

-- which purchase invoice each cost line of a car came from, for the Costs tab
create or replace function public.jp_car_costs(p_file uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('line', l.id, 'kind', l.kind, 'invoice', i.id, 'no', i.no, 'venue', coalesce(v.name, y.name), 'due', i.due_date, 'file_path', i.file_path, 'file_name', i.file_name) order by i.created_at)
      from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open' join public.pay_payees y on y.id = i.payee_id left join public.pay_venues v on v.id = i.venue_id
     where l.file_id = p_file), '[]'::jsonb);
end $$;
revoke all on function public.jp_car_costs(uuid) from public, anon; grant execute on function public.jp_car_costs(uuid) to authenticated;

-- ── the invoices already keyed ──
update public.order_costs o set party = v.name
  from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id join public.pay_venues v on v.id = i.venue_id
 where o.pay_line_id = l.id and o.party is distinct from v.name;
update public.order_costs o set item_key = 'handling' from public.pay_invoice_lines l
 where o.pay_line_id = l.id and l.kind = 'handling' and o.item_key is null and exists (select 1 from public.cost_items where key = 'handling');
do $$ declare x uuid; begin
  for x in select l.id from public.pay_invoice_lines l join public.pay_invoices i on i.id = l.invoice_id and i.status = 'open'
            where l.kind = 'car_price' and l.tax_jpy > 0 and l.file_id is not null and not exists (select 1 from public.order_costs o where o.pay_line_id = l.id) loop
    perform public.pay_line_costs(x);
  end loop;
end $$;

select c.no, o.label, o.amount_jpy::bigint as yen, o.party from public.order_costs o join public.car_files c on c.id = o.file_id where o.pay_line_id is not null order by c.no, o.label;
