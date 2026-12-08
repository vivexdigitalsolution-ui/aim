-- 105: the company profile of Public Auto World Japan Co., Ltd. in one place (hub > Office > Company profile).
--   Run in the Japan Auction project > SQL Editor, after 104. Safe to run again.
--   The invoice details (name, address, phone, email, logo, bank, invoice number, ports, wording) stay where they are (invoice_setup, update 82).
--   This adds the rest of the company's facts, and one read that any signed-in person (marketing, distributors, dealers, staff) may use.
--   That read never returns bank details, invoice rules or the signature.

create table if not exists public.company_profile (
  id           boolean primary key default true check (id),
  data         jsonb not null default '{}'::jsonb,
  updated_at   timestamptz not null default now(),
  updated_name text
);
insert into public.company_profile (id) values (true) on conflict (id) do nothing;
alter table public.company_profile enable row level security;
revoke all on public.company_profile from anon, authenticated;
grant select, insert, update, delete on public.company_profile to service_role;

-- staff open the page (the same people who may open the invoice details)
create or replace function public.company_profile_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.money_need_staff();
  return jsonb_build_object('data', (select data from public.company_profile where id), 'updated_at', (select updated_at from public.company_profile where id), 'updated_name', (select updated_name from public.company_profile where id));
end $$;

-- only an admin changes it
create or replace function public.company_profile_save(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d jsonb; k text;
  keys text[] := array['name_ja', 'address_ja', 'representative', 'established', 'reg_no', 'licence_no', 'website', 'whatsapp', 'hours', 'about'];
begin
  perform public.money_need_admin();
  select data into d from public.company_profile where id for update;
  foreach k in array keys loop
    if p ? k then
      if length(coalesce(p ->> k, '')) > 2000 then raise exception '% is too long', k; end if;
      d := d || jsonb_build_object(k, btrim(coalesce(p ->> k, ''), E' \t\r\n'));
    end if;
  end loop;
  if coalesce(d ->> 'website', '') <> '' and (d ->> 'website') !~* '^https?://' then d := d || jsonb_build_object('website', 'https://' || (d ->> 'website')); end if;
  update public.company_profile set data = d, updated_at = now(), updated_name = public.money_who() where id;
end $$;

-- what anyone signed in may see about the company
create or replace function public.company_public(p_logo boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.invoice_setup; c jsonb;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select * into s from public.invoice_setup where id;
  select data into c from public.company_profile where id;
  c := coalesce(c, '{}'::jsonb);
  return jsonb_build_object(
    'name', coalesce(nullif(btrim(s.data ->> 'company_name'), ''), 'Public Auto World Japan Co., Ltd.'),
    'name_ja', c ->> 'name_ja', 'address', s.data ->> 'address', 'address_ja', c ->> 'address_ja',
    'tel', s.data ->> 'tel', 'email', s.data ->> 'email', 'whatsapp', c ->> 'whatsapp', 'website', c ->> 'website',
    'representative', c ->> 'representative', 'established', c ->> 'established', 'reg_no', c ->> 'reg_no', 'licence_no', c ->> 'licence_no',
    'hours', c ->> 'hours', 'about', c ->> 'about',
    'logo', case when p_logo then (select data from public.invoice_assets where id = s.logo_id) end);
end $$;

do $$
declare f text;
begin
  foreach f in array array['company_profile_get()', 'company_profile_save(jsonb)', 'company_public(boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

select (select count(*) from public.company_profile) as profile_row, (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('company_profile_get', 'company_profile_save', 'company_public')) as functions_made;
