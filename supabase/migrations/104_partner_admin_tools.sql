-- 104: the Partners page in the hub can find an existing account, move it to marketing or distributor, change a partner's details, and delete a login.
--   Run in the Japan Auction project > SQL Editor, after 103. Safe to run again. Admin only, every function.
--   Staff, manager, accounts, Japan staff and admin accounts are never touched here (Staff accounts page).
--   A login is deleted only when it has no bids and no orders (and no team, for a distributor): otherwise suspend it.

-- the list now carries what the edit form needs
create or replace function public.partner_admin() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.comm_settings; fee numeric;
begin
  perform public.money_need_admin();
  select * into s from public.comm_settings where id;
  select greatest(coalesce(max(amt_customer), 0), coalesce(max(amt_dealer), 0)) into fee from public.comm_roles where kind = 'referral' and active;
  return jsonb_build_object('months', s.referral_months, 'fee', fee, 'today', public.money_today(),
    'distributors', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'owner', p.contact_name, 'company_name', p.company_name, 'contact_name', p.contact_name, 'phone', p.phone, 'whatsapp', p.whatsapp,
        'dealers', (select count(*) from public.referrals r join public.introducers x on x.profile_id = r.introducer_id where r.status = 'confirmed' and (x.profile_id = p.id or x.pays_to = p.id)),
        'team', (select count(*) from public.profiles t where t.distributor_id = p.id and t.role = 'marketing'),
        'owed', public.partner_owed(p.id)) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'distributor'), '[]'),
    'marketing', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'company_name', p.company_name, 'contact_name', p.contact_name, 'phone', p.phone, 'whatsapp', p.whatsapp,
        'under', p.distributor_id, 'under_name', (select x.legal_name from public.introducers x where x.profile_id = i.pays_to),
        'dealers', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'confirmed'),
        'leads', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'lead'),
        'owed', case when i.pays_to is null then public.partner_owed(p.id) else 0 end) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'marketing'), '[]'));
end $$;

-- look an account up by its email: what it is, and what stops it being moved or deleted
create or replace function public.partner_find(p_email text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.profiles; o int; b int; team int; staff boolean;
begin
  perform public.money_need_admin();
  select * into p from public.profiles where lower(email) = lower(btrim(coalesce(p_email, '')));
  if p.id is null then return null; end if;
  staff := p.role in ('admin', 'staff', 'manager', 'accounts', 'japan');
  select count(*) into o from public.money_orders where ap_id = p.id or referral_id in (select r.id from public.referrals r where r.introducer_id = p.id);
  select count(*) into b from public.bids where ap_id = p.id;
  select count(*) into team from public.profiles where distributor_id = p.id;
  return jsonb_build_object('id', p.id, 'email', p.email, 'role', p.role, 'status', p.status, 'company_name', p.company_name, 'contact_name', p.contact_name, 'phone', p.phone,
    'orders', o, 'bids', b, 'team', team, 'staff', staff, 'me', p.id = auth.uid(),
    'delete_blocked', case when p.id = auth.uid() then 'This is you.' when staff then 'This is a staff account. Use Staff accounts.'
                           when b > 0 or o > 0 then 'It has ' || b || ' bid(s) and ' || o || ' order(s). Suspend it instead.' when team > 0 then 'It has a team. Move or delete the team first.' end);
end $$;

-- make an existing account a marketing person or a distributor
create or replace function public.partner_move(p_id uuid, p_role text, p_distributor uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.profiles;
begin
  perform public.money_need_admin();
  if p_role not in ('marketing', 'distributor') then raise exception 'Choose marketing or distributor'; end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then raise exception 'Account not found'; end if;
  if t.role in ('admin', 'staff', 'manager', 'accounts', 'japan') then raise exception 'A staff account cannot be moved here'; end if;
  if t.role = 'distributor' and p_role <> 'distributor' and exists (select 1 from public.profiles where distributor_id = t.id) then raise exception 'This distributor has a team: move or delete the team first'; end if;
  if p_role = 'marketing' and p_distributor is not null and not exists (select 1 from public.profiles d where d.id = p_distributor and d.role = 'distributor') then raise exception 'Choose a distributor from the list'; end if;
  update public.profiles set role = p_role, status = 'active', suspended_reason = null,
    distributor_id = case when p_role = 'marketing' then p_distributor end where id = t.id;
end $$;

-- change a partner's details
create or replace function public.partner_edit(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t public.profiles; co text; ct text; ph text; wa text; dist uuid; nm text;
begin
  perform public.money_need_admin();
  select * into t from public.profiles where id = p_id and role in ('marketing', 'distributor');
  if t.id is null then raise exception 'Partner not found'; end if;
  co := case when p ? 'company_name' then nullif(btrim(p ->> 'company_name'), '') else t.company_name end;
  ct := case when p ? 'contact_name' then nullif(btrim(p ->> 'contact_name'), '') else t.contact_name end;
  ph := case when p ? 'phone' then nullif(btrim(p ->> 'phone'), '') else t.phone end;
  wa := case when p ? 'whatsapp' then nullif(btrim(p ->> 'whatsapp'), '') else t.whatsapp end;
  if t.role = 'distributor' and co is null then raise exception 'A distributor needs a company name'; end if;
  if t.role = 'marketing' and ct is null then raise exception 'A marketing person needs a name'; end if;
  dist := t.distributor_id;
  if t.role = 'marketing' and p ? 'distributor_id' then
    dist := nullif(p ->> 'distributor_id', '')::uuid;
    if dist is not null and not exists (select 1 from public.profiles d where d.id = dist and d.role = 'distributor') then raise exception 'Choose a distributor from the list'; end if;
  end if;
  update public.profiles set company_name = co, contact_name = ct, phone = ph, whatsapp = wa, distributor_id = dist where id = t.id;
  nm := coalesce(co, ct, t.email, 'Partner');
  update public.comm_people set name = nm where profile_id = t.id;
end $$;

-- delete a login for good (profile and sign-in), only when nothing hangs on it
create or replace function public.partner_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare f jsonb; t public.profiles;
begin
  perform public.money_need_admin();
  select * into t from public.profiles where id = p_id;
  if t.id is null then raise exception 'Account not found'; end if;
  f := public.partner_find(t.email);
  if f ->> 'delete_blocked' is not null then raise exception '%', f ->> 'delete_blocked'; end if;
  begin
    delete from auth.users where id = t.id;
  exception when foreign_key_violation then
    raise exception 'Records still point to this account. Suspend it instead.';
  end;
end $$;

do $$
declare f text;
begin
  foreach f in array array['partner_admin()', 'partner_find(text)', 'partner_move(uuid,text,uuid)', 'partner_edit(uuid,jsonb)', 'partner_delete(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

select (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('partner_find', 'partner_move', 'partner_edit', 'partner_delete')) as functions_made;
