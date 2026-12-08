-- 106: a marketing person is listed by their own name, and their company is the company they work for.
--   Run in the Japan Auction project > SQL Editor, after 105. Safe to run again.
--   Before: the partner list showed the company typed on the account (for example "PAW-Japan") where the person's name should be.
--   Now: marketing = contact name; company = the distributor they work under, or our company (Company profile) when they work for us.
--   Distributors still show their company name. The commission name of a marketing person is their own name.

-- the company a marketing person works for
create or replace function public.partner_employer(p_distributor uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select coalesce(nullif(btrim(d.company_name), ''), nullif(btrim(d.contact_name), '')) from public.profiles d where d.id = p_distributor and d.role = 'distributor'),
    (select nullif(btrim(s.data ->> 'company_name'), '') from public.invoice_setup s where s.id),
    'Public Auto World Japan Co., Ltd.') $$;

create or replace function public.partner_setup() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm text; c text; pay uuid; st text; i public.introducers; emp text; prev text;
begin
  if new.role not in ('marketing', 'distributor') then return new; end if;
  pay := case when new.role = 'marketing' and exists (select 1 from public.profiles d where d.id = new.distributor_id and d.role = 'distributor') then new.distributor_id end;
  if new.role = 'marketing' then
    nm := coalesce(nullif(btrim(new.contact_name), ''), nullif(btrim(new.company_name), ''), new.email, 'Partner');
    emp := public.partner_employer(pay);
  else
    nm := coalesce(nullif(btrim(new.company_name), ''), nullif(btrim(new.contact_name), ''), new.email, 'Partner');
  end if;
  st := case new.status when 'active' then 'approved' when 'suspended' then 'suspended' else 'pending' end;
  select * into i from public.introducers where profile_id = new.id;
  c := i.code;
  while c is null or exists (select 1 from public.introducers where code = c and profile_id <> new.id) loop
    c := translate(upper(substr(md5(gen_random_uuid()::text), 1, 7)), '01OIL', 'XYZWV');
  end loop;
  insert into public.introducers (profile_id, code, status, legal_name, terms_text, kind, pays_to, approved_at, decided_name)
  values (new.id, c, st, nm, '', new.role, pay, case when st = 'approved' then now() end, 'Company')
  on conflict (profile_id) do update set code = excluded.code, status = excluded.status, legal_name = excluded.legal_name, kind = excluded.kind, pays_to = excluded.pays_to,
    approved_at = coalesce(public.introducers.approved_at, excluded.approved_at);
  if pay is null and not exists (select 1 from public.comm_people where profile_id = new.id) then
    insert into public.comm_people (name, profile_id) values (nm, new.id);
  else
    update public.comm_people set name = nm where profile_id = new.id;
  end if;
  -- the company written on the account follows who they work for
  if new.role = 'marketing' and new.company_name is distinct from emp then
    prev := coalesce(current_setting('auction.system', true), '');
    perform set_config('auction.system', 'on', true);
    update public.profiles set company_name = emp where id = new.id;
    perform set_config('auction.system', prev, true);
  end if;
  return new;
end $$;

-- change a partner's details (104), with the marketing person's own name on the commission
create or replace function public.partner_edit(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t public.profiles; co text; ct text; ph text; wa text; dist uuid;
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
end $$;

-- everyone already in the list
update public.profiles set role = role where role in ('marketing', 'distributor');

do $$
declare f text;
begin
  execute 'revoke all on function public.partner_employer(uuid) from public, anon, authenticated';
  execute 'revoke all on function public.partner_setup() from public, anon, authenticated';
  foreach f in array array['partner_edit(uuid,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

select (select count(*) from public.profiles where role = 'marketing') as marketing_people,
       (select count(*) from public.introducers i join public.profiles p on p.id = i.profile_id where p.role = 'marketing' and i.legal_name = coalesce(nullif(btrim(p.contact_name), ''), p.email)) as listed_by_their_own_name,
       (select string_agg(distinct company_name, ' | ') from public.profiles where role = 'marketing' and distributor_id is null) as company_of_our_people;
