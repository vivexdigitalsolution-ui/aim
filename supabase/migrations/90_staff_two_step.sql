-- 90: two-step sign-in for staff and admin.
--   The second step is a 6-digit code from an authenticator app (Supabase's own two-step, "TOTP").
--   It starts OFF. An admin first sets up their own phone in the hub, signs in with the code, then switches it on for all staff.
--   When it is on, a staff or admin sign-in with only a password can read nothing and change nothing: the database refuses it.
--   Dealers and walk-in viewers are not affected. The scraper (service key) and this SQL editor are not affected.
--
--   LOCKED OUT (for example the only admin lost the phone)? Run in this SQL editor:
--       update public.app_settings set staff_two_step = false;
--   and to forget the old phone of one person:
--       delete from auth.mfa_factors where user_id = (select id from public.profiles where email = 'their@email');
--
-- Run after 89, in the Japan Auction project > SQL Editor. Safe to run again.

alter table public.app_settings add column if not exists staff_two_step boolean not null default false;

-- true when the rule is off, or this sign-in has passed the code
create or replace function public.two_step_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select not coalesce((select staff_two_step from public.app_settings where id), false) or coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
$$;
grant execute on function public.two_step_ok() to anon, authenticated, service_role;

-- every rule that asks "is this staff / an admin?" now also asks for the second step
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff') and status = 'active') and public.two_step_ok()
$$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and status = 'active') and public.two_step_ok()
$$;

-- what the hub needs to know to show the right page (answers for the person asking only)
create or replace function public.two_step_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'required', coalesce((select staff_two_step from public.app_settings where id), false) and exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff')),
    'passed', coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2',
    'enrolled', exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status::text = 'verified'))
$$;
revoke all on function public.two_step_state() from public, anon;
grant execute on function public.two_step_state() to authenticated;

-- the switch: only through the function below
create or replace function public.app_settings_two_step_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.staff_two_step is distinct from old.staff_two_step and auth.uid() is not null and coalesce(current_setting('aim.twostep', true), '') <> 'on' then
    raise exception 'Two-step sign-in is switched on the hub''s Security page';
  end if;
  return new;
end $$;
drop trigger if exists app_settings_two_step_guard_trg on public.app_settings;
create trigger app_settings_two_step_guard_trg before update on public.app_settings for each row execute function public.app_settings_two_step_guard();

create or replace function public.staff_two_step_set(p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin can switch two-step sign-in'; end if;
  if p_on is null then raise exception 'On or off?'; end if;
  -- switching it on needs proof that the admin's own phone works, so nobody locks everyone out
  if p_on and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then raise exception 'First set up your own phone, then sign in with the code'; end if;
  perform set_config('aim.twostep', 'on', true);
  update public.app_settings set staff_two_step = p_on where id;
  perform set_config('aim.twostep', '', true);
end $$;
revoke all on function public.staff_two_step_set(boolean) from public, anon;
grant execute on function public.staff_two_step_set(boolean) to authenticated;

create or replace function public.staff_two_step_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'on', coalesce((select staff_two_step from public.app_settings where id), false),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.contact_name), ''), nullif(btrim(p.company_name), ''), p.email), 'email', p.email, 'role', p.role, 'status', p.status,
          'enrolled', exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status::text = 'verified')) order by p.role, p.email)
        from public.profiles p where p.role in ('admin', 'staff')), '[]'::jsonb));
end $$;
revoke all on function public.staff_two_step_list() from public, anon;
grant execute on function public.staff_two_step_list() to authenticated;

-- a lost or new phone: an admin forgets the old one and signs that person out everywhere; they set up again at the next sign-in
create or replace function public.staff_two_step_reset(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only an admin can reset a second step'; end if;
  if p_user = auth.uid() then raise exception 'Another admin has to reset your own'; end if;
  if not exists (select 1 from public.profiles where id = p_user and role in ('admin', 'staff')) then raise exception 'Staff accounts only'; end if;
  delete from auth.mfa_factors where user_id = p_user;
  begin
    delete from auth.sessions where user_id = p_user;
  exception when others then raise warning 'sessions not ended for %: %', p_user, sqlerrm;
  end;
end $$;
revoke all on function public.staff_two_step_reset(uuid) from public, anon;
grant execute on function public.staff_two_step_reset(uuid) to authenticated;

-- the gate before every data request (as in 88, plus the second step)
create or replace function public.check_request() returns void
language plpgsql security definer set search_path = public as $$
declare v_path text := coalesce(current_setting('request.path', true), ''); v_method text := coalesce(current_setting('request.method', true), '');
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return; end if;      -- visitors and the scraper's service key
  -- staff who have passed only the password: nothing but their own profile (to show the right page) and the question about the second step
  if not public.two_step_ok() and exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff')) then
    if v_path ~ '/rpc/two_step_state$' then return; end if;
    if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
    raise sqlstate 'PT403' using message = 'two_step_required', hint = 'Type the code from your authenticator app.';
  end if;
  if public.session_ok() then return; end if;
  -- a sign-in that is not the working one may only register its device, and read its own profile (to show the right page)
  if v_path ~ '/rpc/claim_device$' then return; end if;
  if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
  -- a suspended Partner dealer: only their membership, their payments and invoices, and sending a slip
  if v_path ~ '/rpc/(my_membership|plan_contact|my_money|my_late|money_inv_view|money_slip_submit)$' and public.membership_held() then return; end if;
  if v_path ~ '/plans$' and v_method in ('GET', 'HEAD') and public.membership_held() then return; end if;
  raise sqlstate 'PT403' using message = 'device_not_verified', hint = 'This account is in use on another device.';
end $$;

notify pgrst, 'reload schema';

-- every line should say true (the switch itself stays off until you turn it on in the hub)
select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'app_settings' and column_name = 'staff_two_step') as switch_added,
       not (select staff_two_step from public.app_settings where id) as still_off,
       not has_function_privilege('anon', 'public.staff_two_step_reset(uuid)', 'execute') and not has_function_privilege('anon', 'public.staff_two_step_set(boolean)', 'execute') as closed_to_visitors,
       has_table_privilege('postgres', 'auth.mfa_factors', 'delete') as reset_will_work;
