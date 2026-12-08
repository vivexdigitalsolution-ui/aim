-- 103: two new roles for AIM and Lite (not the hub): marketing (a person) and distributor (a company with its own marketing people).
--   Run in the Japan Auction project > SQL Editor, after 102. Safe to run again.
--   They ride on the introducer programme: each gets an approved introducer record and a link/code; no IC or bank form (the company has those).
--   A dealer who registers with their code is tied to that person for good. Commission = the Referral amount in Commission setup.
--   A marketing person of a distributor earns nothing themselves: the commission is paid to the distributor company.
--   The referral period is now 2 months (was 12), also for introducers already recorded.

-- ── 1. Roles and links ──
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('admin', 'staff', 'manager', 'accounts', 'ap_holder', 'customer', 'japan', 'marketing', 'distributor'));
alter table public.profiles add column if not exists distributor_id uuid references public.profiles(id) on delete set null;
alter table public.introducers add column if not exists kind text not null default 'introducer';
alter table public.introducers drop constraint if exists introducers_kind_check;
alter table public.introducers add constraint introducers_kind_check check (kind in ('introducer', 'marketing', 'distributor'));
alter table public.introducers add column if not exists pays_to uuid references public.profiles(id) on delete set null;
alter table public.introducers add column if not exists pay_note text;        -- admin only: how this person or company is paid
alter table public.introducers alter column ic_no drop not null;
alter table public.introducers alter column bank_name drop not null;
alter table public.introducers alter column bank_account drop not null;

-- only an admin may add or change these accounts (the two guards keep their lists; the new roles are added to the live text)
do $$
declare f text; def text; new_def text;
begin
  foreach f in array array['profiles_guard', 'profiles_role_guard'] loop
    select pg_get_functiondef(p.oid) into def from pg_proc p where p.proname = f and p.pronamespace = 'public'::regnamespace;
    if def is null then raise exception 'function % not found', f; end if;
    if def like '%''marketing''%' then continue; end if;
    new_def := replace(def, '''manager'', ''accounts''', '''manager'', ''accounts'', ''marketing'', ''distributor''');
    if new_def = def then raise exception 'the role list in % was not found: stop and tell the developer', f; end if;
    execute new_def;
  end loop;
end $$;

-- ── 2. The referral period is 2 months ──
alter table public.comm_settings alter column referral_months set default 2;
update public.comm_settings set referral_months = 2, updated_at = now() where id and referral_months <> 2;
update public.comm_settings set intro_terms = replace(intro_terms, '12 months', '2 months') where id and intro_terms like '%12 months%';
update public.referrals set until = least(until, (confirmed_on + make_interval(months => 2))::date - 1)
 where status = 'confirmed' and confirmed_on is not null and until is not null and until > (confirmed_on + make_interval(months => 2))::date - 1;

-- ── 3. The commission goes to the company when the introducer works under a distributor ──
do $$
declare def text; new_def text;
begin
  select pg_get_functiondef('public.comm_referral(uuid)'::regprocedure) into def;
  if def like '%coalesce(i.pays_to, i.profile_id)%' then return; end if;
  new_def := replace(def, 'from public.comm_people where profile_id = i.profile_id;', 'from public.comm_people where profile_id = coalesce(i.pays_to, i.profile_id);');
  if new_def = def then raise exception 'comm_referral was not changed: stop and tell the developer'; end if;
  execute new_def;
end $$;

-- ── 4. Setting a person up: an approved introducer record with a code, and a name commission is paid under ──
create or replace function public.partner_setup() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm text; c text; pay uuid; st text; i public.introducers;
begin
  if new.role not in ('marketing', 'distributor') then return new; end if;
  nm := coalesce(nullif(btrim(new.company_name), ''), nullif(btrim(new.contact_name), ''), new.email, 'Partner');
  pay := case when new.role = 'marketing' and exists (select 1 from public.profiles d where d.id = new.distributor_id and d.role = 'distributor') then new.distributor_id end;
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
  end if;
  return new;
end $$;
drop trigger if exists partner_setup_trg on public.profiles;
create trigger partner_setup_trg after insert or update of role, status, distributor_id, company_name, contact_name on public.profiles
  for each row execute function public.partner_setup();
-- anyone already given the role before this ran
update public.profiles set role = role where role in ('marketing', 'distributor');

-- ── 5. A partner's own screens ──
create or replace function public.partner_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles; i public.introducers; s public.comm_settings; fee numeric; dist boolean; under_ text; mine jsonb;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or me.role not in ('marketing', 'distributor') or me.status <> 'active' then raise exception 'This is for marketing and distributor accounts'; end if;
  dist := me.role = 'distributor';
  select * into i from public.introducers where profile_id = me.id;
  select * into s from public.comm_settings where id;
  select greatest(coalesce(max(amt_customer), 0), coalesce(max(amt_dealer), 0)) into fee from public.comm_roles where kind = 'referral' and active;
  select coalesce(nullif(btrim(d.company_name), ''), d.contact_name) into under_ from public.profiles d where d.id = i.pays_to;
  mine := public.comm_mine();
  return jsonb_build_object('kind', me.role, 'name', i.legal_name, 'code', i.code, 'under', under_, 'months', s.referral_months, 'fee', fee, 'today', public.money_today(),
    'earnings', mine,
    'dealers', coalesce((select jsonb_agg(jsonb_build_object('name', r.name, 'by', x.legal_name, 'mine', x.profile_id = me.id, 'since', r.confirmed_on, 'until', r.until, 'over', r.until < public.money_today(),
        'stage', coalesce((select case when o.status in ('cancelled', 'resold') then 'Order cancelled' when o.delivered_on is not null then 'Car delivered'
                                       when o.vessel is not null or o.arrived_on is not null then 'Car on the way' else 'Car ordered' end
                           from public.money_orders o where o.referral_id = r.id order by o.created_at desc limit 1), 'No car yet'),
        'cars', (select count(*) from public.money_orders o where o.referral_id = r.id and o.status not in ('cancelled', 'resold')),
        'delivered', (select count(*) from public.money_orders o where o.referral_id = r.id and o.delivered_on is not null and o.status not in ('cancelled', 'resold'))) order by r.confirmed_on desc)
      from public.referrals r join public.introducers x on x.profile_id = r.introducer_id
      where r.status = 'confirmed' and (x.profile_id = me.id or (dist and x.pays_to = me.id))), '[]'),
    'waiting', (select count(*) from public.referrals r join public.introducers x on x.profile_id = r.introducer_id where r.status = 'lead' and (x.profile_id = me.id or (dist and x.pays_to = me.id))),
    'team', case when dist then coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', coalesce(t.contact_name, t.email), 'email', t.email, 'status', t.status,
        'dealers', (select count(*) from public.referrals r where r.introducer_id = t.id and r.status = 'confirmed')) order by t.created_at)
      from public.profiles t where t.distributor_id = me.id and t.role = 'marketing'), '[]') end);
end $$;

-- a distributor pauses or restarts one of its own people
create or replace function public.partner_team_set(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare t public.profiles;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'distributor' and status = 'active') then raise exception 'Distributors only'; end if;
  select * into t from public.profiles where id = p_id and distributor_id = auth.uid() and role = 'marketing';
  if t.id is null then raise exception 'That person is not in your team'; end if;
  perform set_config('auction.system', 'on', true);
  update public.profiles set status = case when p_active then 'active' else 'suspended' end,
    suspended_reason = case when p_active then null else 'Paused by the distributor' end where id = t.id;
  perform set_config('auction.system', 'off', true);
end $$;

-- ── 6. Admin: everyone in the programme, and what is owed ──
create or replace function public.partner_admin() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.comm_settings; fee numeric;
begin
  perform public.money_need_admin();
  select * into s from public.comm_settings where id;
  select greatest(coalesce(max(amt_customer), 0), coalesce(max(amt_dealer), 0)) into fee from public.comm_roles where kind = 'referral' and active;
  return jsonb_build_object('months', s.referral_months, 'fee', fee, 'today', public.money_today(),
    'distributors', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'owner', p.contact_name,
        'dealers', (select count(*) from public.referrals r join public.introducers x on x.profile_id = r.introducer_id where r.status = 'confirmed' and (x.profile_id = p.id or x.pays_to = p.id)),
        'team', (select count(*) from public.profiles t where t.distributor_id = p.id and t.role = 'marketing'),
        'owed', public.partner_owed(p.id)) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'distributor'), '[]'),
    'marketing', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', i.legal_name, 'email', p.email, 'status', p.status, 'code', i.code, 'note', i.pay_note,
        'under', p.distributor_id, 'under_name', (select x.legal_name from public.introducers x where x.profile_id = i.pays_to),
        'dealers', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'confirmed'),
        'leads', (select count(*) from public.referrals r where r.introducer_id = p.id and r.status = 'lead'),
        'owed', case when i.pays_to is null then public.partner_owed(p.id) else 0 end) order by i.legal_name)
      from public.profiles p join public.introducers i on i.profile_id = p.id where p.role = 'marketing'), '[]'));
end $$;

-- referral commission earned or approved and not yet paid, for one person's name
create or replace function public.partner_owed(p_profile uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(c.amount), 0) from public.comm_people q
  join public.money_orders o on o.referral_id is not null
  cross join lateral public.comm_calc(o.id) c
  where q.profile_id = p_profile and c.person_id = q.id and c.kind = 'referral' and c.state in ('earned', 'approved') $$;

create or replace function public.partner_note(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  update public.introducers set pay_note = nullif(btrim(p_note), '') where profile_id = p_id and kind in ('marketing', 'distributor');
  if not found then raise exception 'Partner not found'; end if;
end $$;

-- ── 7. Who may call what ──
do $$
declare f text;
begin
  foreach f in array array['partner_setup()', 'partner_owed(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['partner_me()', 'partner_team_set(uuid,boolean)', 'partner_admin()', 'partner_note(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- check: all true or small numbers
select (select referral_months from public.comm_settings where id) as months_now,
       (select count(*) from public.referrals where status = 'confirmed' and until > (confirmed_on + make_interval(months => 2))::date - 1) as still_longer_than_2_months,
       (select pg_get_functiondef('public.comm_referral(uuid)'::regprocedure) like '%pays_to%') as commission_to_company,
       (select pg_get_functiondef('public.profiles_role_guard()'::regprocedure) like '%marketing%') as guard_knows_roles,
       (select pg_get_constraintdef(oid) like '%distributor%' from pg_constraint where conname = 'profiles_role_check' and conrelid = 'public.profiles'::regclass) as roles_ok;
