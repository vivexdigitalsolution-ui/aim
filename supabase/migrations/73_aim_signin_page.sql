-- 73: for the AIM sign-in page.   Run in the Japan Auction project > SQL Editor. Safe to run again.
-- The app works before this runs: the rate card then has no figures, and acceptances are only kept in the account's sign-up details.
--
--   1. What a visitor (not signed in) may see: the published yen rate with its date, and the support contact. Nothing else.
--   2. A record of who accepted which version of the Terms, and when. Dealers cannot add, change or delete it.

-- ── 1. The rate shown is the bank's published one from currency_rates, never a rate staff typed in ──
create or replace function public.public_signin_info() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'jpy_rate', r.rate, 'rate_date', r.rate_date,
    'support', (select to_jsonb(s) ->> 'support_contact' from public.app_settings s limit 1))      -- the column comes with update 72
  from (select 1) one
  left join lateral (
    select rate, rate_date from public.currency_rates
     where from_currency = 'JPY' and to_currency = 'MYR' and rate > 0
     order by rate_date desc, source_updated_at desc nulls last limit 1) r on true
$$;
revoke all on function public.public_signin_info() from public;
grant execute on function public.public_signin_info() to anon, authenticated;

-- ── 2. Terms acceptances ──
create table if not exists public.terms_acceptances (
  user_id     uuid not null references auth.users(id) on delete cascade,
  version     text not null,
  accepted_at timestamptz not null default now(),      -- the database's clock, not the visitor's
  primary key (user_id, version)
);
alter table public.terms_acceptances enable row level security;
drop policy if exists terms_acceptances_read on public.terms_acceptances;
create policy terms_acceptances_read on public.terms_acceptances for select to authenticated using (user_id = auth.uid() or public.is_staff());
revoke all on public.terms_acceptances from anon, authenticated;
grant select on public.terms_acceptances to authenticated;
grant select, insert, update, delete on public.terms_acceptances to service_role;

-- written once, from the sign-up form. A failure here must never stop someone signing up.
create or replace function public.record_terms_acceptance() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.raw_user_meta_data ->> 'terms_version', '') <> '' then
    insert into public.terms_acceptances (user_id, version) values (new.id, left(new.raw_user_meta_data ->> 'terms_version', 60))
      on conflict do nothing;
  end if;
  return new;
exception when others then
  raise warning 'terms acceptance not recorded: %', sqlerrm;
  return new;
end $$;
drop trigger if exists on_auth_user_terms on auth.users;
create trigger on_auth_user_terms after insert on auth.users for each row execute function public.record_terms_acceptance();

notify pgrst, 'reload schema';
