-- 85: each commission role has its own list of people.   Run in the Japan Auction project > SQL Editor, after 84. Safe to run again.
--   Commission setup: tick everyone who can do a role. On an order, one of them is chosen for the role.
--   A role with nobody ticked offers everybody.

alter table public.comm_roles add column if not exists people uuid[] not null default '{}';
update public.comm_roles set people = array[usual_person] where usual_person is not null and cardinality(people) = 0;

create or replace function public.comm_setup_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r record; s jsonb := p -> 'settings'; rid uuid; kind_ text; list uuid[]; usual uuid;
begin
  perform public.money_need_admin();
  if s is not null then
    update public.comm_settings set
      point_dealer = coalesce(s ->> 'point_dealer', point_dealer), point_customer = coalesce(s ->> 'point_customer', point_customer),
      point_stock = coalesce(s ->> 'point_stock', point_stock), referral_months = coalesce((nullif(s ->> 'referral_months', ''))::int, referral_months),
      updated_at = now(), updated_name = public.money_who()
    where id;
  end if;
  for r in select * from jsonb_to_recordset(coalesce(p -> 'roles', '[]')) as x(id uuid, name text, amt_dealer numeric, amt_customer numeric, amt_stock numeric, tick_label text, tick_amount numeric, tick_on_stock boolean, usual_person uuid, active boolean, sort int, people jsonb) loop
    if btrim(coalesce(r.name, '')) = '' then raise exception 'Every role needs a name'; end if;
    if (nullif(btrim(r.tick_label), '') is null) <> (r.tick_amount is null) then raise exception '%: a tick needs both a name and an amount', r.name; end if;
    rid := r.id;
    if rid is null then
      insert into public.comm_roles (name, sort) values (btrim(r.name), coalesce(r.sort, 100)) returning id into rid;
    end if;
    select kind into kind_ from public.comm_roles where id = rid;
    if kind_ is null then raise exception 'Role not found'; end if;
    if kind_ = 'sales' and greatest(coalesce(r.amt_dealer, 0), coalesce(r.amt_customer, 0), coalesce(r.amt_stock, 0)) > 100 then raise exception 'A percentage cannot be above 100'; end if;
    -- who can do this role; the usual one must be among them
    if r.people is not null then
      select coalesce(array_agg(c.id order by c.name), '{}') into list from public.comm_people c where c.id::text in (select jsonb_array_elements_text(r.people));
      usual := case when r.usual_person = any (list) then r.usual_person when cardinality(list) = 1 then list[1] end;
    else                                                      -- a screen from before this update: the list is kept
      select people into list from public.comm_roles where id = rid;
      usual := r.usual_person;
      if usual is not null and not usual = any (list) then list := list || usual; end if;
    end if;
    if kind_ = 'referral' then list := '{}'; usual := null; end if;
    update public.comm_roles set people = list, name = btrim(r.name), amt_dealer = r.amt_dealer, amt_customer = r.amt_customer, amt_stock = r.amt_stock,
      tick_label = nullif(btrim(r.tick_label), ''), tick_amount = r.tick_amount, tick_on_stock = coalesce(r.tick_on_stock, false),
      usual_person = usual, active = coalesce(r.active, true)
    where id = rid;
  end loop;
end $$;

create or replace function public.comm_order_get(p_order uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.money_orders;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_order;
  if o.id is null then raise exception 'Order not found'; end if;
  perform public.comm_make(o.id);
  return jsonb_build_object('kind', o.kind, 'is_stock', o.is_stock, 'status', o.status, 'body_price', o.body_price, 'discount', o.discount,
    'lines', coalesce((select jsonb_agg(to_jsonb(x) || jsonb_build_object('choices', coalesce((select to_jsonb(r.people) from public.comm_lines l join public.comm_roles r on r.id = l.role_id where l.id = x.id), '[]'::jsonb))) from public.comm_calc(o.id) x), '[]'),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name) from public.comm_people p where p.active), '[]'),
    'points', (select jsonb_build_object('company', case when o.is_stock then s.point_stock when o.kind = 'dealer' then s.point_dealer else s.point_customer end) from public.comm_settings s where s.id));
end $$;

create or replace function public.comm_order_save(p_order uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; r record; l public.comm_lines; n int := 0;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.status in ('cancelled', 'resold') then raise exception 'A cancelled order earns no commission'; end if;
  if p ? 'discount' then
    if o.kind <> 'customer' then raise exception 'Only a sale to a customer has a discount'; end if;
    update public.money_orders set discount = (nullif(p ->> 'discount', ''))::numeric where id = o.id;
  end if;
  if coalesce((p ->> 'refresh')::boolean, false) then
    delete from public.comm_lines where order_id = o.id and approved_at is null and payout_id is null;
    perform public.comm_make(o.id);
  end if;
  for r in select value as v from jsonb_array_elements(coalesce(p -> 'lines', '[]')) loop
    select * into l from public.comm_lines where id = (r.v ->> 'id')::uuid and order_id = o.id;
    if l.id is null then raise exception 'That line is not on this order'; end if;
    if l.approved_at is not null then raise exception '% is approved already: take the approval back first', l.role_name; end if;
    if r.v ? 'override' and nullif(r.v ->> 'override', '') is not null and btrim(coalesce(r.v ->> 'override_reason', l.override_reason, '')) = '' then
      raise exception '%: say why the amount is changed', l.role_name; end if;
    if r.v ? 'person_id' and l.kind <> 'referral' and nullif(r.v ->> 'person_id', '') is not null and (r.v ->> 'person_id')::uuid is distinct from l.person_id
       and exists (select 1 from public.comm_roles x where x.id = l.role_id and cardinality(x.people) > 0 and not (r.v ->> 'person_id')::uuid = any (x.people)) then
      raise exception '%: that person is not on the list for this role (see Commission setup)', l.role_name; end if;
    update public.comm_lines set
      person_id = case when r.v ? 'person_id' and l.kind <> 'referral' then (nullif(r.v ->> 'person_id', ''))::uuid else person_id end,
      tick = coalesce((r.v ->> 'tick')::boolean, tick),
      override = case when r.v ? 'override' then (nullif(r.v ->> 'override', ''))::numeric else override end,
      override_reason = case when r.v ? 'override' and nullif(r.v ->> 'override', '') is null then null when r.v ? 'override_reason' then nullif(btrim(r.v ->> 'override_reason'), '') else override_reason end
    where id = l.id;
    n := n + 1;
  end loop;
  perform public.money_log(o.id, 'Commission saved');
end $$;
