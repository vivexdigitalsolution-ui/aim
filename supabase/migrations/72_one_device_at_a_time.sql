-- 72: one dealer account, one device at a time.   Run after 71, in the Japan Auction project > SQL Editor. Safe to run again.
--
-- BEFORE running this:
--   a. Deploy the new AIM and PAW-J Partner apps (an old app cannot register its device, so dealers would see nothing).
--   b. Supabase > Authentication > Email Templates > Magic Link: the email must show the code, {{ .Token }}.
--   c. Set up your own email sender (SMTP). Supabase's built-in sender allows only a few emails an hour.
--
-- Rules (dealer accounts only; staff and walk-in customers are not touched):
--   * One sign-in works at a time. The newest one wins; the database refuses the older one.
--   * Moving to another device needs a code sent to the account's email, every time. The same device does not need it.
--   * A device above the limit (app_settings.max_devices, 5) suspends the account until staff reactivate it.
--
-- UNDO, if dealers or staff cannot use the apps after running it:
--   alter role authenticator reset pgrst.db_pre_request;  notify pgrst, 'reload config';
--   create or replace function public.session_ok() returns boolean language sql stable as 'select true';

alter table public.app_settings add column if not exists max_devices     int not null default 5 check (max_devices between 1 and 50);
alter table public.app_settings add column if not exists support_contact text;     -- shown to a suspended dealer, e.g. a WhatsApp number or email

create table if not exists public.ap_devices (
  user_id       uuid not null references public.profiles(id) on delete cascade,
  device_id     text not null,
  label         text,                        -- "Chrome on Windows"
  first_seen_at timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  cleared_at    timestamptz,                 -- staff reset: no longer counts towards the limit
  primary key (user_id, device_id)
);
create table if not exists public.ap_sessions (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  session_id text not null,                  -- the one sign-in that works (the session_id inside the login token)
  device_id  text not null,
  claimed_at timestamptz not null default now()
);
create table if not exists public.ap_device_events (
  id        bigint generated always as identity primary key,
  user_id   uuid not null references public.profiles(id) on delete cascade,
  device_id text,
  label     text,
  event     text not null,                   -- first_device | switched | suspended | reset
  at        timestamptz not null default now()
);
create index if not exists ap_device_events_user_idx on public.ap_device_events (user_id, at desc);

-- Staff may look. A dealer may not read these at all: someone sharing a password must not learn the other device's id.
alter table public.ap_devices       enable row level security;
alter table public.ap_sessions      enable row level security;
alter table public.ap_device_events enable row level security;
drop policy if exists ap_devices_staff on public.ap_devices;
create policy ap_devices_staff on public.ap_devices for select to authenticated using (public.is_staff());
drop policy if exists ap_sessions_staff on public.ap_sessions;
create policy ap_sessions_staff on public.ap_sessions for select to authenticated using (public.is_staff());
drop policy if exists ap_device_events_staff on public.ap_device_events;
create policy ap_device_events_staff on public.ap_device_events for select to authenticated using (public.is_staff());
revoke all on public.ap_devices, public.ap_sessions, public.ap_device_events from anon, authenticated;
grant select on public.ap_devices, public.ap_sessions, public.ap_device_events to authenticated;
grant select, insert, update, delete on public.ap_devices, public.ap_sessions, public.ap_device_events to service_role;

-- ── Is this sign-in the one that works? (true for everyone who is not a dealer) ──
create or replace function public.session_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'ap_holder')
      or exists (select 1 from public.ap_sessions s where s.user_id = auth.uid() and s.session_id = (auth.jwt() ->> 'session_id'))
$$;
grant execute on function public.session_ok() to anon, authenticated, service_role;

-- the other check most access rules use (tier_at_least from migration 71 already asks session_ok)
create or replace function public.is_active_ap() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'ap_holder' and status = 'active') and public.session_ok()
$$;
-- the two big car lists ask once per request, not once per car (otherwise the extra check would slow thousands of rows)
alter policy lots_ap on public.lots using (my_eligible and (select public.is_active_ap()));
alter policy one_price_ap on public.one_price_lots using (
  (select public.is_active_ap())
  and (deadline > now() or (source = 'asnet' and deadline is null))
  and mfg_year is not null
  and mfg_year >= extract(year from now())::int - coalesce((select max_car_age_years from public.app_settings where id), 5));

-- ── The app calls this after sign-in, and every minute. Answers: ok | verify | suspended ──
create or replace function public.claim_device(p_device_id text, p_label text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p public.profiles; cur public.ap_sessions; v_sid text := auth.jwt() ->> 'session_id';
  v_max int; v_support text; v_known boolean; v_count int; v_proof boolean; v_same boolean; v_first boolean;
  v_label text := nullif(left(btrim(coalesce(p_label, '')), 120), '');
begin
  if auth.uid() is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into p from public.profiles where id = auth.uid() for update;      -- one claim at a time for one account
  if p.id is null or p.role <> 'ap_holder' then return jsonb_build_object('state', 'ok'); end if;
  select coalesce(max(max_devices), 5), max(support_contact) into v_max, v_support from public.app_settings;
  if p.status = 'suspended' and p.suspended_reason like 'Too many devices%' then
    return jsonb_build_object('state', 'suspended', 'max', v_max, 'support', v_support);
  end if;
  if p.status <> 'active' then return jsonb_build_object('state', 'ok'); end if;     -- waiting or suspended by staff: nothing to register
  if v_sid is null or p_device_id is null or p_device_id !~ '^[A-Za-z0-9-]{16,80}$' then raise exception 'not allowed' using errcode = '42501'; end if;

  select * into cur from public.ap_sessions where user_id = p.id;
  v_same := coalesce(cur.device_id = p_device_id, false);
  v_first := cur.user_id is null and not exists (select 1 from public.ap_devices d where d.user_id = p.id and d.cleared_at is null);

  if not v_same and not v_first then
    -- proof: this sign-in used an emailed code or link in the last 10 minutes, and AFTER the other device took the account
    select exists (
      select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array' then auth.jwt() -> 'amr' else '[]'::jsonb end) a
      where a ->> 'method' in ('otp', 'magiclink', 'recovery', 'invite', 'email/signup')
        and to_timestamp((a ->> 'timestamp')::double precision) > now() - interval '10 minutes'
        and to_timestamp((a ->> 'timestamp')::double precision) >= coalesce(date_trunc('second', cur.claimed_at), '-infinity'::timestamptz)
    ) into v_proof;
    if not v_proof then return jsonb_build_object('state', 'verify', 'max', v_max); end if;
  end if;

  select exists (select 1 from public.ap_devices d where d.user_id = p.id and d.device_id = p_device_id and d.cleared_at is null) into v_known;
  if not v_known then
    select count(*) into v_count from public.ap_devices d where d.user_id = p.id and d.cleared_at is null;
    insert into public.ap_devices as d (user_id, device_id, label) values (p.id, p_device_id, v_label)
      on conflict (user_id, device_id) do update set label = excluded.label, first_seen_at = now(), last_seen_at = now(), cleared_at = null;
    if v_count >= v_max then
      insert into public.ap_device_events (user_id, device_id, label, event) values (p.id, p_device_id, v_label, 'suspended');
      delete from public.ap_sessions where user_id = p.id;
      perform set_config('auction.system', 'on', true);                       -- lets this function change the account status
      update public.profiles set status = 'suspended', suspended_at = now(),
             suspended_reason = 'Too many devices: used on more than ' || v_max || ' different devices' where id = p.id;
      perform set_config('auction.system', '', true);
      perform public.notify_staff('device_limit', 'Dealer suspended: too many devices',
        coalesce(p.company_name, p.contact_name, p.email, 'A dealer') || ' used more than ' || v_max || ' devices.', '/aps', null);
      return jsonb_build_object('state', 'suspended', 'max', v_max, 'support', v_support);
    end if;
  else
    update public.ap_devices set last_seen_at = now(), label = coalesce(v_label, label) where user_id = p.id and device_id = p_device_id;
  end if;

  if not v_same then
    insert into public.ap_device_events (user_id, device_id, label, event) values (p.id, p_device_id, v_label, case when v_first then 'first_device' else 'switched' end);
  end if;
  insert into public.ap_sessions as s (user_id, session_id, device_id) values (p.id, v_sid, p_device_id)
    on conflict (user_id) do update set session_id = excluded.session_id, device_id = excluded.device_id,
      claimed_at = case when s.session_id = excluded.session_id then s.claimed_at else now() end;
  return jsonb_build_object('state', 'ok', 'max', v_max);
end $$;
revoke all on function public.claim_device(text, text) from public, anon;
grant execute on function public.claim_device(text, text) to authenticated;

-- ── Staff: forget a dealer's devices (new phone, new computer) ──
create or replace function public.clear_ap_devices(p_ap uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.ap_devices set cleared_at = now() where user_id = p_ap and cleared_at is null;
  delete from public.ap_sessions where user_id = p_ap;
  insert into public.ap_device_events (user_id, event) values (p_ap, 'reset');
end $$;
revoke all on function public.clear_ap_devices(uuid) from public, anon, authenticated;

create or replace function public.reset_ap_devices(p_ap uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed' using errcode = '42501'; end if;
  perform public.clear_ap_devices(p_ap);
end $$;
revoke all on function public.reset_ap_devices(uuid) from public, anon;
grant execute on function public.reset_ap_devices(uuid) to authenticated;

-- reactivating a dealer who was suspended for devices also clears the list, or the next new device would suspend them again
create or replace function public.profiles_device_reset() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.clear_ap_devices(new.id);
  return null;
end $$;
drop trigger if exists profiles_device_reset_trg on public.profiles;
create trigger profiles_device_reset_trg after update on public.profiles
  for each row when (old.status = 'suspended' and new.status = 'active' and old.suspended_reason like 'Too many devices%')
  execute function public.profiles_device_reset();

-- ── The gate: Supabase runs this before EVERY data request. Many rules and functions read the profile directly, so one gate covers them all. ──
create or replace function public.check_request() returns void
language plpgsql security definer set search_path = public as $$
declare v_path text := coalesce(current_setting('request.path', true), ''); v_method text := coalesce(current_setting('request.method', true), '');
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return; end if;      -- visitors and the scraper's service key
  if public.session_ok() then return; end if;
  -- a sign-in that is not the working one may only register its device, and read its own profile (to show the right page)
  if v_path ~ '/rpc/claim_device$' then return; end if;
  if v_path ~ '/profiles$' and v_method in ('GET', 'HEAD') then return; end if;
  raise sqlstate 'PT403' using message = 'device_not_verified', hint = 'This account is in use on another device.';
end $$;
grant execute on function public.check_request() to anon, authenticated, service_role;

alter role authenticator set pgrst.db_pre_request = 'public.check_request';
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
