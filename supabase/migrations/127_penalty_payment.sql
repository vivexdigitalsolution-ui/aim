-- 127: a penalty (late payment fee) can be received with a transfer.
-- It is real money in the Japan account, but it is NOT part of the invoice: it never reduces what the invoice still owes,
-- never counts toward the deposit or balance, and never counts as "floating" against the invoice.
--  * money_calc, money_rating, comm_calc: live versions (read from the database on 2026-12-11) with penalty payments left out of the sums
--  * settlement_record: accepts the kind 'penalty'
-- Run after 126. Safe to run twice.

alter table public.money_payments drop constraint if exists money_payments_kind_check;
alter table public.money_payments add constraint money_payments_kind_check check (kind in ('booking', 'deposit', 'balance', 'other', 'penalty', 'refund'));

create or replace function public.money_calc(p_order uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $$
declare
  o public.money_orders; s public.money_settings; today date := public.money_today();
  total numeric; paid numeric; refunded numeric; net numeric; waiting numeric; waiting_n int;
  dep numeric := 0; dep_left numeric := 0; book_left numeric := 0; out_ numeric := 0;
  next_what text; next_amount numeric; next_due date; late int := 0; stage text; refund_due numeric := 0; dep_open boolean;
begin
  select * into o from public.money_orders where id = p_order;
  if o.id is null then return null; end if;
  select * into s from public.money_settings where id;
  if o.kind = 'dealer' then select coalesce(sum(amount), 0) into total from public.money_charges where order_id = o.id;
  else total := coalesce(o.total_price, 0); end if;
  select coalesce(sum(amount) filter (where status = 'confirmed' and kind not in ('refund', 'penalty')), 0),
         coalesce(sum(amount) filter (where status = 'confirmed' and kind = 'refund'), 0),
         coalesce(sum(amount) filter (where status in ('waiting', 'recorded') and kind <> 'penalty'), 0),
         count(*) filter (where status in ('waiting', 'recorded') and kind <> 'penalty')
    into paid, refunded, waiting, waiting_n from public.money_payments where order_id = o.id;
  net := paid - refunded;
  if o.dep_mode = 'amount' then dep := coalesce(o.dep_value, 0);
  elsif o.dep_mode = 'percent' then dep := round(coalesce(case when o.kind = 'dealer' then total else o.body_price end, 0) * coalesce(o.dep_value, 0) / 100, case when o.currency = 'JPY' then 0 else 2 end); end if;
  if total > 0 then dep := least(dep, total); end if;
  out_ := greatest(total - net, 0);
  dep_left := greatest(dep - net, 0);

  if o.status = 'open' then
    -- a deposit is asked for: a dealer after the invoice; a loan customer only once the loan is approved
    dep_open := case when o.kind = 'dealer' then o.invoiced_on is not null when o.pay_type = 'loan' then o.loan_status = 'approved' else true end;
    if o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status in ('none', 'submitted') then
      book_left := greatest(coalesce(o.booking_amount, 0) - net, 0);
      if book_left > 0 then next_what := 'booking'; next_amount := book_left; next_due := o.deposit_due; end if;
    elsif o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then null;
    elsif dep_open and dep_left > 0 then next_what := 'deposit'; next_amount := dep_left; next_due := o.deposit_due;
    elsif dep_open and out_ > 0 then next_what := 'balance'; next_amount := out_; next_due := o.balance_due;
    end if;
    if next_what is not null and next_due < today then late := today - next_due; end if;
    if dep_open and out_ > 0 and o.balance_due < today then late := greatest(late, today - o.balance_due); end if;
  end if;

  if (o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected') or (o.status = 'cancelled' and o.refundable) then refund_due := greatest(net, 0); end if;

  stage := case
    when o.status = 'completed' then 'Completed'
    when o.status = 'cancelled' then 'Cancelled'
    when o.status = 'resold' then 'Refused by dealer, resold'
    when o.kind = 'stock' then case when o.yard_on is not null then 'Company stock, in the yard' else 'Company stock, not in the yard yet' end
    when o.kind = 'dealer' and o.invoiced_on is null then 'Invoice to issue'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'rejected' then 'Loan rejected'
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'none' then case when book_left > 0 then 'Waiting for booking' else 'Booking received, submit the loan' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.loan_status = 'submitted' then 'Loan submitted'
    when dep_left > 0 then case when o.kind = 'dealer' then 'Waiting for deposit' else 'Collect deposit' end
    when o.kind = 'customer' and o.pay_type = 'loan' and o.unit_agreed_on is null and o.bought_on is null then 'Agree the unit'
    when o.kind = 'customer' and o.bought_on is null then 'Deposit paid, buy the car'
    when o.arrived_on is not null and out_ > 0 then case when o.pay_type = 'loan' then 'Arrived, waiting for the bank' else 'Arrived, collect balance' end
    when o.arrived_on is not null and o.delivered_on is null then 'Arrived, to deliver'
    when o.delivered_on is not null then case when out_ > 0 then 'Delivered, money outstanding' else 'Delivered' end
    when o.vessel is not null or o.bl_no is not null then case when out_ > 0 then 'Shipped, waiting for balance' else 'Shipped' end
    when out_ > 0 then 'Waiting for balance'
    else 'Fully paid' end;

  return jsonb_build_object('total', total, 'paid', paid, 'refunded', refunded, 'net', net, 'waiting', waiting, 'waiting_n', waiting_n,
    'deposit', dep, 'deposit_left', dep_left, 'outstanding', case when o.status = 'open' then out_ else 0 end,
    'next_what', next_what, 'next_amount', next_amount, 'next_due', next_due, 'late_days', late,
    'near', next_due is not null and next_due >= today and next_due - today <= s.near_days,
    'stage', stage, 'refund_due', refund_due);
end $$;

create or replace function public.money_rating(p_ap uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $$
declare
  today date := public.money_today(); o record; c jsonb; part record; paid_on date; until_ date;
  lates int := 0; longest int := 0; now_late int := 0; seen int := 0; d int;
begin
  for o in select * from public.money_orders where ap_id = p_ap and kind = 'dealer' and invoiced_on is not null and status <> 'cancelled' loop
    seen := seen + 1;
    c := public.money_calc(o.id);
    now_late := greatest(now_late, (c ->> 'late_days')::int);
    for part in select * from (values (o.deposit_due, (c ->> 'deposit')::numeric), (o.balance_due, (c ->> 'total')::numeric)) v(due, need) loop
      continue when part.due is null or part.need <= 0 or part.due < today - 365;
      -- the day the money that arrived first covered this part
      select min(x.paid_on) into paid_on from (
        select p.paid_on, sum(case when p.kind = 'refund' then -p.amount else p.amount end) over (order by p.paid_on, p.created_at, p.id) as run
        from public.money_payments p where p.order_id = o.id and p.status = 'confirmed' and p.kind <> 'penalty') x where x.run >= part.need;
      until_ := coalesce(paid_on, o.closed_on, today);
      d := until_ - part.due;
      if d > 0 then lates := lates + 1; longest := greatest(longest, d); end if;
    end loop;
  end loop;
  return jsonb_build_object('rating', case when lates >= 3 or now_late > 7 then 'poor' when lates >= 1 then 'watch' else 'good' end,
    'lates', lates, 'longest', longest, 'late_now', now_late, 'orders', seen);
end $$;

create or replace function public.comm_calc(p_order uuid)
 returns table(id uuid, role_name text, kind text, calc text, base numeric, tick_label text, tick_amount numeric, tick boolean, person_id uuid, person text, amount numeric, override numeric, override_reason text, sort integer, state text, earned_on date, note text, approved_name text, approved_self boolean, paid_on date, bank_ref text)
 language plpgsql
 stable security definer
 set search_path to 'public'
as $$
#variable_conflict use_column
declare
  o public.money_orders; s public.comm_settings; c jsonb; ref jsonb; point_ text; company_on date; full_on date; void_ boolean; body numeric;
begin
  select * into o from public.money_orders m where m.id = p_order;
  if o.id is null then return; end if;
  select * into s from public.comm_settings x where x.id;
  c := public.money_calc(o.id);
  ref := public.comm_referral(o.id);
  void_ := o.status in ('cancelled', 'resold');
  -- delivered and paid in full: the later of the delivery and the last money
  if o.kind <> 'stock' and o.delivered_on is not null and (c ->> 'total')::numeric > 0 and (c ->> 'net')::numeric >= (c ->> 'total')::numeric then
    full_on := greatest(o.delivered_on, (select max(p.paid_on) from public.money_payments p where p.order_id = o.id and p.status = 'confirmed' and p.kind <> 'penalty'));
  end if;
  point_ := case when o.is_stock then s.point_stock when o.kind = 'dealer' then s.point_dealer else s.point_customer end;
  company_on := case point_ when 'port' then o.arrived_on when 'yard' then o.yard_on else full_on end;
  body := greatest(coalesce(o.body_price, 0) - coalesce(o.discount, 0), 0);

  return query
  with x as (
    select l.*,
      case when l.kind = 'referral' then (ref ->> 'person')::uuid else l.person_id end as who,
      case when l.override is not null then l.override
           when l.calc = 'percent' then round(l.base * body / 100, 2)
           when l.tick and l.tick_amount is not null then l.tick_amount
           else l.base end as worth,
      case when l.kind = 'company' then company_on else full_on end as due_on
    from public.comm_lines l where l.order_id = o.id)
  select x.id, x.role_name, x.kind, x.calc, x.base, x.tick_label, x.tick_amount, x.tick,
    coalesce(x.approved_person, x.who),
    (select p.name from public.comm_people p where p.id = coalesce(x.approved_person, x.who)),
    coalesce(x.approved_amount, case when x.kind = 'referral' and x.who is null then 0 else x.worth end),
    x.override, x.override_reason, x.sort,
    case
      when x.takeback_id is not null then 'taken back'
      when x.payout_id is not null then case when void_ then 'to take back' else 'paid' end
      when void_ then 'cancelled'
      when x.approved_at is not null then 'approved'
      when x.kind = 'referral' and x.who is null then 'none'
      when x.worth = 0 then 'none'
      when x.due_on is null then 'waiting'
      when x.who is null then 'no person'
      else 'earned' end,
    x.due_on,
    case when x.kind = 'referral' then ref ->> 'note' end,
    x.approved_name, x.approved_self,
    (select y.paid_on from public.comm_payouts y where y.id = x.payout_id),
    (select y.bank_ref from public.comm_payouts y where y.id = x.payout_id)
  from x order by x.sort, x.role_name;
end $$;

-- settlement_record as in 126, accepting the kind penalty
create or replace function public.settlement_record(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; o2 public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
  cur_ text; sent_ numeric := (nullif(p ->> 'sent_amount', ''))::numeric;
  note_ text := nullif(btrim(p ->> 'note'), ''); grp uuid; x jsonb; xk text; xa numeric; names text := '';
begin
  perform public.money_need_staff();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'Enter the amount the dealer sent'; end if;
  if kind_ is null or kind_ not in ('booking', 'deposit', 'balance', 'other', 'penalty') then raise exception 'Choose what the money is for'; end if;
  if o.status <> 'open' then raise exception 'This order is closed'; end if;
  if day_ is null or day_ > public.money_today() then raise exception 'Enter the date the dealer transferred (not in the future)'; end if;
  cur_ := public.ap_currency(o.ap_id);
  if sent_ is not null and sent_ <= 0 then sent_ := null; end if;
  if ref_ is not null and exists (select 1 from public.money_payments where upper(btrim(bank_ref)) = upper(ref_) and status in ('recorded', 'confirmed') and id is distinct from (nullif(p ->> 'payment_id', ''))::uuid) then
    raise exception 'This bank reference is already used'; end if;
  if jsonb_typeof(p -> 'also') = 'array' and jsonb_array_length(p -> 'also') > 0 then grp := gen_random_uuid(); end if;

  if nullif(p ->> 'payment_id', '') is not null then
    select * into pay from public.money_payments where id = (p ->> 'payment_id')::uuid and order_id = o.id;
    if pay.id is null or pay.status <> 'waiting' then raise exception 'That slip is not waiting any more'; end if;
    if coalesce(slip_, pay.slip_path) is null then raise exception 'Keep the dealer''s slip with the payment'; end if;
    update public.money_payments set kind = kind_, amount = amt, paid_on = day_, transfer_on = day_, bank_ref = coalesce(ref_, bank_ref), note = coalesce(note_, note),
      slip_path = coalesce(slip_, slip_path), status = 'recorded', recorded_name = public.money_who(),
      sent_currency = cur_, sent_amount = sent_, transfer_group = grp where id = pay.id;
    id_ := pay.id; slip_ := coalesce(slip_, pay.slip_path);
  else
    if slip_ is null then raise exception 'Keep the dealer''s slip with the payment (PDF or picture)'; end if;
    insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group)
    values (o.id, kind_, amt, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp) returning id into id_;
  end if;
  perform public.money_log(o.id, 'Dealer transfer recorded: ' || kind_ || ' ' || public.money_fmt(o.currency, amt) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' (floating until Accounts confirm it cleared)');

  if grp is not null then
    for x in select * from jsonb_array_elements(p -> 'also') loop
      xa := (nullif(x ->> 'amount', ''))::numeric; xk := coalesce(nullif(x ->> 'kind', ''), 'balance');
      if coalesce(xa, 0) <= 0 then continue; end if;
      if xk not in ('booking', 'deposit', 'balance', 'other', 'penalty') then raise exception 'Choose what the money is for'; end if;
      select * into o2 from public.money_orders where id = (x ->> 'order_id')::uuid for update;
      if o2.id is null or o2.id = o.id then raise exception 'Choose another invoice of the same dealer'; end if;
      if o2.kind <> 'dealer' or o2.status <> 'open' then raise exception 'Invoice % cannot take a payment', o2.no; end if;
      if not ((o.ap_id is not null and o2.ap_id = o.ap_id) or (o.ap_id is null and o2.party_name = o.party_name)) then raise exception 'Invoice % belongs to another dealer', o2.no; end if;
      insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group)
      values (o2.id, xk, xa, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp);
      names := names || case when names = '' then '' else ', ' end || o2.no;
      perform public.money_log(o2.id, 'Dealer transfer recorded: ' || xk || ' ' || public.money_fmt(o2.currency, xa) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' together with ' || o.no || ' (floating until Accounts confirm it cleared)');
    end loop;
    perform public.money_log(o.id, 'The same transfer also pays: ' || names);
  end if;
  return id_;
end $$;

-- check: the constraint allows penalty (expect true)
select pg_get_constraintdef(oid) like '%penalty%' as penalty_allowed from pg_constraint where conname = 'money_payments_kind_check' and conrelid = 'public.money_payments'::regclass;
