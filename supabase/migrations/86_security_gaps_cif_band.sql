-- 86: closes three security gaps and switches on the CIF band for cars of ¥14,000,000 and up. Safe to run more than once.
-- Run in the Supabase SQL Editor. The last query shows the result: every column must read true.

-- A. housekeeping() could be run by anyone without signing in (its "staff only" check lets a caller with no user through).
--    Staff keep the button on AP holders > Settings; the daily job uses the server key.
revoke execute on function public.housekeeping() from public, anon;
grant execute on function public.housekeeping() to authenticated, service_role;

-- B. notify_staff() could be called by anyone to put any text and link in every staff member's alerts.
--    Only other database functions need it, and they run as the owner, so no signed-in user keeps the right.
revoke execute on function public.notify_staff(text, text, text, text, uuid) from public, anon, authenticated;
grant execute on function public.notify_staff(text, text, text, text, uuid) to service_role;

-- C. Any staff account could make itself admin, or change an admin. Now only an admin changes a role,
--    or edits another staff or admin account. Staff still manage dealers and customers, and their own contact details.
create or replace function public.profiles_role_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- no user: the SQL editor and the server key. 'auction.system': the database's own functions (e.g. turning a new account into a walk-in customer)
  if auth.uid() is null or coalesce(current_setting('auction.system', true), '') = 'on' or public.is_admin() then return new; end if;
  if new.id is distinct from old.id then raise exception 'An account cannot be moved'; end if;
  if new.role is distinct from old.role then raise exception 'Only an admin can change a role'; end if;
  if old.role in ('admin', 'staff') and old.id <> auth.uid() then raise exception 'Only an admin can change a staff or admin account'; end if;
  return new;
end $$;

drop trigger if exists profiles_role_guard_trg on public.profiles;
create trigger profiles_role_guard_trg before update on public.profiles for each row execute function public.profiles_role_guard();

-- D. CIF: everything from ¥14,000,000 is 5% of the car price. The row was in the table but switched off, so such an order got no fee.
--    Only that exact row is switched on; change it any time on the CIF rates page.
update public.cif_rates set active = true, updated_at = now()
 where from_jpy = 14000000 and to_jpy is null and mode = 'percent' and value = 5 and not active;

select
  not has_function_privilege('anon', 'public.housekeeping()', 'execute') as cleanup_closed_to_visitors,
  has_function_privilege('authenticated', 'public.housekeeping()', 'execute') as cleanup_button_still_works,
  not has_function_privilege('anon', 'public.notify_staff(text, text, text, text, uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.notify_staff(text, text, text, text, uuid)', 'execute') as notify_staff_closed,
  exists (select 1 from pg_trigger where tgname = 'profiles_role_guard_trg' and not tgisinternal) as role_guard_on,
  exists (select 1 from public.cif_rates where active and from_jpy = 14000000 and to_jpy is null) as cif_14m_band_on;
