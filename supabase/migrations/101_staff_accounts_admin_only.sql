-- Staff accounts are made and changed by an admin only.
-- Until now any active staff member could change the role or status of any profile straight from the API (the screens hid it, the database allowed it).
-- Now: a staff member (not admin) cannot give anyone the staff, Japan staff or admin role, cannot change anyone's role,
-- and cannot suspend, reactivate or edit another staff / Japan staff / admin account. Dealers are unchanged.
-- Replaces profiles_guard from migration 35 (the latest version) and adds only the new rule.

create or replace function public.profiles_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active') then
    new.activated_at := now();
    new.suspended_at := null; new.suspended_reason := null;
  end if;
  -- staff who are not admin: no staff accounts, no role changes, no touching another staff account
  if auth.uid() is not null and coalesce(current_setting('auction.system', true), '') <> 'on' and public.is_staff() and not public.is_admin() then
    if tg_op = 'INSERT' and new.role in ('staff', 'japan', 'admin') then raise exception 'Only an admin can add staff accounts'; end if;
    if tg_op = 'UPDATE' and (new.role is distinct from old.role
        or (old.id <> auth.uid() and old.role in ('staff', 'japan', 'admin'))) then raise exception 'Only an admin can change staff accounts'; end if;
  end if;
  if auth.uid() is null or coalesce(current_setting('auction.system', true), '') = 'on' or public.is_staff() then return new; end if;
  if tg_op = 'UPDATE' and (
       new.role is distinct from old.role or new.status is distinct from old.status
    or new.bid_limit_jpy is distinct from old.bid_limit_jpy or new.open_limit_jpy is distinct from old.open_limit_jpy
    or new.fee_rule_id is distinct from old.fee_rule_id or new.history_until is distinct from old.history_until
    or new.activated_at is distinct from old.activated_at or new.last_order_at is distinct from old.last_order_at
    or new.suspended_at is distinct from old.suspended_at or new.suspended_reason is distinct from old.suspended_reason
    or new.notes is distinct from old.notes
    or new.tier is distinct from old.tier
    or new.service_level_id is distinct from old.service_level_id
    or new.expires_at is distinct from old.expires_at
    or new.customer_filters is distinct from old.customer_filters
    or new.access_hours is distinct from old.access_hours) then
    raise exception 'You can only change your contact details';
  end if;
  return new;
end $$;

-- A last look
select (select count(*) from pg_trigger where tgname = 'profiles_guard_trg') = 1 as guard_in_place,
       (select prosrc like '%Only an admin can change staff accounts%' from pg_proc where proname = 'profiles_guard') as admin_only_rule;
