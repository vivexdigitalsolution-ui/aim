-- Hub, Partners page: the Edit box can set the Version (AIM or Partner) of a marketing person or distributor.
-- Both functions are the live ones, with the version added: partner_admin sends it, partner_edit saves it. Safe to run again.
create or replace function public.partner_admin() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare s public.comm_settings; fee numeric;
begin
  perform public.money_need_admin();
  select * into s from public.comm_settings where id;
  select greatest(coalesce(max(amt_customer), 0), coalesce(max(amt_dealer), 0)) into fee from public.comm_roles where kind = 'referral' and active;
  return jsonb_build_object('months', s.referral_months, 'fee', fee, 'today', public.money_today(),
    'distributors', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'owner', p.contact_name, 'company_name', p.company_name, 'contact_name', p.contact_name, 'phone', p.phone, 'whatsapp', p.whatsapp, 'app_version', p.app_version,
        'dealers', (select count(*) from public.referrals r join public.introducers x on x.profile_id = r.introducer_id where r.status = 'confirmed' and (x.profile_id = p.id or x.pays_to = p.id)),
        'team', (select count(*) from public.profiles t where t.distributor_id = p.id and t.role = 'marketing'),
        'owed', public.partner_owed(p.id)) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'distributor'), '[]'),
    'marketing', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'company_name', p.company_name, 'contact_name', p.contact_name, 'phone', p.phone, 'whatsapp', p.whatsapp, 'app_version', p.app_version,
        'under', p.distributor_id, 'under_name', (select x.legal_name from public.introducers x where x.profile_id = i.pays_to),
        'dealers', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'confirmed'),
        'leads', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'lead'),
        'owed', case when i.pays_to is null then public.partner_owed(p.id) else 0 end) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'marketing'), '[]'));
end $$;

create or replace function public.partner_edit(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path to 'public' as $$
declare t public.profiles; co text; ct text; ph text; wa text; dist uuid; av text;
begin
  perform public.money_need_admin();
  select * into t from public.profiles where id = p_id and role in ('marketing', 'distributor');
  if t.id is null then raise exception 'Partner not found'; end if;
  co := case when p ? 'company_name' then nullif(btrim(p ->> 'company_name'), '') else t.company_name end;
  ct := case when p ? 'contact_name' then nullif(btrim(p ->> 'contact_name'), '') else t.contact_name end;
  ph := case when p ? 'phone' then nullif(btrim(p ->> 'phone'), '') else t.phone end;
  wa := case when p ? 'whatsapp' then nullif(btrim(p ->> 'whatsapp'), '') else t.whatsapp end;
  av := case when p ? 'app_version' then p ->> 'app_version' else t.app_version end;
  if av not in ('aim', 'partner') then raise exception 'Version must be AIM or Partner'; end if;
  if t.role = 'distributor' and co is null then raise exception 'A distributor needs a company name'; end if;
  if t.role = 'marketing' and ct is null then raise exception 'A marketing person needs a name'; end if;
  dist := t.distributor_id;
  if t.role = 'marketing' and p ? 'distributor_id' then
    dist := nullif(p ->> 'distributor_id', '')::uuid;
    if dist is not null and not exists (select 1 from public.profiles d where d.id = dist and d.role = 'distributor') then raise exception 'Choose a distributor from the list'; end if;
  end if;
  -- the guard of file 88 lets a version change through only when this switch is on (it is off again at the end of the statement's transaction)
  if av is distinct from t.app_version then perform set_config('aim.version', 'on', true); end if;
  update public.profiles set company_name = co, contact_name = ct, phone = ph, whatsapp = wa, distributor_id = dist, app_version = av where id = t.id;
  perform set_config('aim.version', '', true);
end $$;
