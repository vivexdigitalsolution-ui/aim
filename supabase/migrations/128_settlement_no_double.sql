-- 128: a deposit or balance that is already cleared or floating cannot be recorded again (no double payment).
-- Checked in the database, not only on the page. The check counts cleared money and floating money (sent, not cleared yet) and ignores voided payments.
-- Deposit: refused when the deposit is already covered. Balance and full payment: refused when the whole invoice is already covered.
-- settlement_record is the 127 version with the check added. Run after 127. Safe to run twice.

create or replace function public.settlement_not_twice(p_order uuid, p_kind text, p_skip numeric) returns void
language plpgsql stable security definer set search_path = public as $$
declare c jsonb := public.money_calc(p_order); fl numeric := greatest((c ->> 'waiting')::numeric - coalesce(p_skip, 0), 0); no_ text;
begin
  select no into no_ from public.money_orders where id = p_order;
  if p_kind = 'deposit' and (c ->> 'deposit_left')::numeric - fl <= 0 then raise exception 'The deposit of % is already paid or waiting to clear', no_; end if;
  if p_kind = 'balance' and (c ->> 'outstanding')::numeric - fl <= 0 then raise exception '% is already paid or waiting to clear in full', no_; end if;
end $$;
revoke all on function public.settlement_not_twice(uuid, text, numeric) from public, anon;

create or replace function public.settlement_record(p_order uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; o2 public.money_orders; pay public.money_payments; id_ uuid; amt numeric := (nullif(p ->> 'amount', ''))::numeric; kind_ text := p ->> 'kind';
  ref_ text := nullif(btrim(p ->> 'bank_ref'), ''); day_ date := (nullif(p ->> 'transfer_on', ''))::date; slip_ text := nullif(p ->> 'slip_path', '');
  cur_ text; cc jsonb; skip numeric := 0; sent_ numeric := (nullif(p ->> 'sent_amount', ''))::numeric;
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
  if nullif(p ->> 'payment_id', '') is not null then select coalesce(sum(amount), 0) into skip from public.money_payments where id = (p ->> 'payment_id')::uuid and status in ('waiting', 'recorded'); end if;
  perform public.settlement_not_twice(o.id, kind_, skip);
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
      perform public.settlement_not_twice(o2.id, xk, 0);
      insert into public.money_payments (order_id, kind, amount, paid_on, transfer_on, bank_ref, note, slip_path, recorded_name, sent_currency, sent_amount, transfer_group)
      values (o2.id, xk, xa, day_, day_, ref_, note_, slip_, public.money_who(), cur_, sent_, grp);
      names := names || case when names = '' then '' else ', ' end || o2.no;
      perform public.money_log(o2.id, 'Dealer transfer recorded: ' || xk || ' ' || public.money_fmt(o2.currency, xa) || ', sent ' || to_char(day_, 'DD Mon YYYY') || ' together with ' || o.no || ' (floating until Accounts confirm it cleared)');
    end loop;
    perform public.money_log(o.id, 'The same transfer also pays: ' || names);
  end if;
  return id_;
end $$;

select count(*) as functions from pg_proc where pronamespace = 'public'::regnamespace and proname in ('settlement_not_twice', 'settlement_record'); -- expect 2
