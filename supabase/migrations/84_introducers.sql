-- 84: the introducer programme.   Run in the Japan Auction project > SQL Editor, after 83. Safe to run again.
--   Anyone with an existing account (dealer, customer, staff, admin) may apply; an admin approves. One level only.
--   A new buyer is recorded by registering with the code, or, for a walk-in, by pressing yes on a confirm link.
--   The referral is earned when the buyer's car is delivered and paid in full, with the delivery inside the buyer's months.
--   Nothing on one's own or own company's car, or on a sale the introducer closes as salesperson.

-- ── 1. Records. No browser reads these tables: only the functions below ──
create table if not exists public.introducers (
  profile_id   uuid primary key references public.profiles(id) on delete cascade,
  code         text unique,
  status       text not null default 'pending' check (status in ('pending', 'approved', 'refused', 'suspended')),
  legal_name   text not null,
  ic_no        text not null,
  ic_path      text,
  bank_name    text not null,
  bank_account text not null,
  terms_text   text not null,                 -- the wording that was accepted
  applied_at   timestamptz not null default now(),
  approved_at  timestamptz,
  decided_name text,
  note         text
);
create table if not exists public.referrals (
  id               uuid primary key default gen_random_uuid(),
  introducer_id    uuid not null references public.introducers(profile_id) on delete cascade,
  buyer_profile_id uuid unique references public.profiles(id) on delete set null,
  name             text not null,
  phone            text,
  phone_key        text,
  wants            text,
  source           text not null check (source in ('registration', 'link', 'staff')),
  status           text not null default 'lead' check (status in ('lead', 'confirmed', 'rejected', 'existing')),
  token            uuid not null unique default gen_random_uuid(),
  created_at       timestamptz not null default now(),
  confirmed_on     date,
  until            date,
  flag             text
);
create unique index if not exists referrals_one_per_phone on public.referrals (phone_key) where status = 'confirmed' and phone_key is not null;
create index if not exists referrals_introducer_idx on public.referrals (introducer_id);
alter table public.money_orders add column if not exists referral_id uuid references public.referrals(id) on delete set null;
alter table public.comm_settings add column if not exists intro_terms text;
update public.comm_settings set intro_terms = concat_ws(E'\n',
  '1. You introduce new buyers only. Someone who already has an account or an order cannot be claimed.',
  '2. You earn a referral fee, set by the company, for each car your buyer buys that is delivered within the buyer''s period (12 months from their confirmation unless the company says otherwise) and paid in full. After that period the buyer earns you nothing.',
  '3. One level only. Nothing is paid for bringing in another introducer.',
  '4. Nothing is earned on your own car or your own company''s car, or on a sale you close yourself as salesperson.',
  '5. A cancelled order earns nothing. Anything already paid for it is taken off your next payment.',
  '6. Never collect or ask for money from a buyer. All payments go to the company''s own account. Tell the buyer you may receive a commission. Promise no price, delivery date, car condition or loan approval.',
  '7. Ask a person''s permission before giving us their details, and keep what you learn about buyers private.',
  '8. The company may suspend or end your agreement if you break these terms or the law. Buyers of a suspended introducer stop earning.',
  '9. You are responsible for your own tax. The company may deduct and report any tax the law requires.')
where id and intro_terms is null;

do $$
declare t text;
begin
  foreach t in array array['introducers', 'referrals'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

-- the IC photos: private; each person writes in their own folder, only they and admins read
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('introducer-ids', 'introducer-ids', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
drop policy if exists introducer_ids_insert on storage.objects;
create policy introducer_ids_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'introducer-ids' and name like (auth.uid())::text || '/%');
drop policy if exists introducer_ids_read on storage.objects;
create policy introducer_ids_read on storage.objects for select to authenticated
  using (bucket_id = 'introducer-ids' and (name like (auth.uid())::text || '/%' or (select public.is_admin())));

-- ── 2. Helpers (not callable from a browser) ──
create or replace function public.intro_phone(p text) returns text language sql immutable as $$
  select case when length(d) < 9 then null when d like '60%' then '0' || substr(d, 3) else d end
  from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') d) x $$;

-- is this person already ours? (then nobody can claim them)
create or replace function public.intro_existing(p_phone text, p_except uuid default null) returns boolean
language sql stable security definer set search_path = public as $$
  select p_phone is not null and (
    exists (select 1 from public.money_orders o where public.intro_phone(o.party_phone) = p_phone and (p_except is null or o.ap_id is distinct from p_except))
    or exists (select 1 from public.profiles q where q.id is distinct from p_except and q.status <> 'pending'
               and (public.intro_phone(q.phone) = p_phone or public.intro_phone(q.whatsapp) = p_phone))) $$;

-- something that looks like family or the same business: shown to staff, who decide
create or replace function public.intro_flag(p_introducer uuid, p_phone text, p_buyer uuid) returns text
language sql stable security definer set search_path = public as $$
  select nullif(concat_ws(', ',
    case when p_phone is not null and p_phone in (public.intro_phone(i.phone), public.intro_phone(i.whatsapp)) then 'same phone as the introducer' end,
    case when nullif(lower(btrim(b.address)), '') = nullif(lower(btrim(i.address)), '') then 'same address' end,
    case when nullif(lower(btrim(b.company_name)), '') = nullif(lower(btrim(i.company_name)), '') then 'same company name' end), '')
  from public.profiles i left join public.profiles b on b.id = p_buyer where i.id = p_introducer $$;

create or replace function public.intro_mask(p text) returns text language sql immutable as $$
  select coalesce(string_agg(left(w, 2) || repeat('*', greatest(length(w) - 2, 2)), ' ' order by n), '**')
  from regexp_split_to_table(btrim(coalesce(p, '')), '\s+') with ordinality t(w, n) where w <> '' $$;

-- ── 3. Recording a buyer ──
-- a new account that signed up with a code is recorded when staff first activate it
create or replace function public.intro_on_activate() returns trigger
language plpgsql security definer set search_path = public as $$
declare code_ text; u record; i public.introducers; k text; months int;
begin
  if new.status <> 'active' or (tg_op = 'UPDATE' and old.status is distinct from 'pending') then return new; end if;
  begin
    select raw_user_meta_data ->> 'referral_code' as code, created_at, email_confirmed_at into u from auth.users where id = new.id;
    code_ := upper(btrim(coalesce(u.code, '')));
    if code_ = '' or u.email_confirmed_at is null then return new; end if;
    select * into i from public.introducers where code = code_ and status = 'approved';
    if i.profile_id is null or i.profile_id = new.id or u.created_at < i.approved_at then return new; end if;
    k := public.intro_phone(new.phone);
    if public.intro_existing(k, new.id) or exists (select 1 from public.money_orders where ap_id = new.id) then return new; end if;
    if exists (select 1 from public.referrals where buyer_profile_id = new.id or (status = 'confirmed' and phone_key = k)) then return new; end if;
    select referral_months into months from public.comm_settings where id;
    insert into public.referrals (introducer_id, buyer_profile_id, name, phone, phone_key, source, status, confirmed_on, until, flag)
    values (i.profile_id, new.id, coalesce(nullif(btrim(new.company_name), ''), nullif(btrim(new.contact_name), ''), new.email, 'New dealer'), new.phone, k, 'registration', 'confirmed',
            public.money_today(), (public.money_today() + make_interval(months => months))::date - 1, public.intro_flag(i.profile_id, k, new.id));
  exception when others then
    raise warning 'referral not recorded for %: %', new.id, sqlerrm;      -- approving an account must never fail because of this
  end;
  return new;
end $$;
drop trigger if exists intro_on_activate_trg on public.profiles;
create trigger intro_on_activate_trg after insert or update of status on public.profiles for each row execute function public.intro_on_activate();

-- an order of a recorded buyer carries the referral: set when the order is made (or a stock car is sold), never afterwards
create or replace function public.intro_link_order() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.referral_id is not null or new.kind = 'stock' then return new; end if;
  if tg_op = 'UPDATE' and not (old.kind = 'stock' and new.kind = 'customer') then return new; end if;
  select r.id into new.referral_id from public.referrals r
   where r.status = 'confirmed' and (case when new.kind = 'dealer' then r.buyer_profile_id = new.ap_id else r.phone_key = public.intro_phone(new.party_phone) end)
   order by r.confirmed_on limit 1;
  return new;
end $$;
drop trigger if exists intro_link_order_trg on public.money_orders;
create trigger intro_link_order_trg before insert or update of kind on public.money_orders for each row execute function public.intro_link_order();

-- who gets the referral on an order, and if nobody, why (replaces the placeholder of 83)
create or replace function public.comm_referral(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.money_orders; r public.referrals; i public.introducers; who uuid; no_ text; p public.profiles;
begin
  select * into o from public.money_orders where id = p_order;
  if o.referral_id is null then return jsonb_build_object('person', null, 'note', 'no introducer'); end if;
  select * into r from public.referrals where id = o.referral_id;
  select * into i from public.introducers where profile_id = r.introducer_id;
  select * into p from public.profiles where id = i.profile_id;
  select id into who from public.comm_people where profile_id = i.profile_id;
  no_ := case
    when r.status <> 'confirmed' then 'the introduction is not confirmed'
    when i.status <> 'approved' then i.legal_name || ' is ' || i.status || ' as introducer'
    when o.ap_id = i.profile_id or (nullif(btrim(p.company_name), '') is not null and lower(btrim(p.company_name)) = lower(btrim(o.party_name))) then 'the introducer''s own car'
    when exists (select 1 from public.comm_lines l join public.comm_people c on c.id = coalesce(l.approved_person, l.person_id)
                 where l.order_id = o.id and l.kind = 'sales' and c.profile_id = i.profile_id) then i.legal_name || ' closed this sale and takes the sales commission only'
    when o.delivered_on is not null and o.delivered_on > r.until then 'delivered after the buyer''s period, which ended ' || to_char(r.until, 'DD Mon YYYY')
    when o.delivered_on is null and public.money_today() > r.until then 'the buyer''s period ended ' || to_char(r.until, 'DD Mon YYYY') || ' before delivery'
  end;
  if no_ is not null then return jsonb_build_object('person', null, 'note', no_); end if;
  return jsonb_build_object('person', who, 'note', 'must be delivered by ' || to_char(r.until, 'DD Mon YYYY'));
end $$;

-- ── 4. Signed in: apply, and my referrals ──
create or replace function public.intro_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); i public.introducers; terms text;
begin
  if me is null or not exists (select 1 from public.profiles where id = me and status = 'active') then raise exception 'Sign in with an active account'; end if;
  select * into i from public.introducers where profile_id = me;
  if i.profile_id is not null and i.status <> 'refused' then raise exception 'You have applied already'; end if;
  if btrim(coalesce(p ->> 'legal_name', '')) = '' or btrim(coalesce(p ->> 'ic_no', '')) = '' or btrim(coalesce(p ->> 'bank_name', '')) = '' or btrim(coalesce(p ->> 'bank_account', '')) = '' then
    raise exception 'Fill in your name, IC number, bank and account number'; end if;
  if coalesce(p ->> 'ic_path', '') not like me::text || '/%' then raise exception 'Attach a photo of your IC'; end if;
  if not coalesce((p ->> 'accept')::boolean, false) or not coalesce((p ->> 'adult')::boolean, false) then raise exception 'Tick both boxes'; end if;
  select intro_terms into terms from public.comm_settings where id;
  insert into public.introducers (profile_id, legal_name, ic_no, ic_path, bank_name, bank_account, terms_text)
  values (me, btrim(p ->> 'legal_name'), btrim(p ->> 'ic_no'), p ->> 'ic_path', btrim(p ->> 'bank_name'), btrim(p ->> 'bank_account'), coalesce(terms, ''))
  on conflict (profile_id) do update set status = 'pending', legal_name = excluded.legal_name, ic_no = excluded.ic_no, ic_path = excluded.ic_path,
    bank_name = excluded.bank_name, bank_account = excluded.bank_account, terms_text = excluded.terms_text, applied_at = now(), note = null;
  insert into public.notifications (user_id, kind, title, body, link)
    select q.id, 'intro', 'New introducer application', btrim(p ->> 'legal_name'), '/introducers' from public.profiles q where q.role = 'admin' and q.status = 'active';
end $$;

create or replace function public.intro_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); i public.introducers; s public.comm_settings; fee numeric;
begin
  if me is null then raise exception 'Sign in first'; end if;
  select * into i from public.introducers where profile_id = me;
  select * into s from public.comm_settings where id;
  select greatest(coalesce(max(amt_customer), 0), coalesce(max(amt_dealer), 0)) into fee from public.comm_roles where kind = 'referral' and active;
  return jsonb_build_object('status', i.status, 'code', case when i.status = 'approved' then i.code end, 'name', i.legal_name, 'note', i.note,
    'terms', s.intro_terms, 'months', s.referral_months, 'fee', fee, 'today', public.money_today(),
    'buyers', coalesce((select jsonb_agg(jsonb_build_object('name', public.intro_mask(r.name), 'until', r.until, 'over', r.until < public.money_today(),
        'stage', coalesce((select case when o.status in ('cancelled', 'resold') then 'Order cancelled' when o.delivered_on is not null then 'Car delivered'
                                       when o.vessel is not null or o.arrived_on is not null then 'Car on the way' else 'Car ordered' end
                           from public.money_orders o where o.referral_id = r.id order by o.created_at desc limit 1), 'No car yet'),
        'cars', (select count(*) from public.money_orders o where o.referral_id = r.id)) order by r.confirmed_on desc)
      from public.referrals r where r.introducer_id = me and r.status = 'confirmed'), '[]'),
    'waiting', (select count(*) from public.referrals r where r.introducer_id = me and r.status = 'lead'));
end $$;

-- ── 5. Staff and admin ──
create or replace function public.intro_admin() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare adm boolean := public.is_admin();
begin
  perform public.money_need_staff();
  return jsonb_build_object('admin', adm, 'today', public.money_today(), 'terms', (select intro_terms from public.comm_settings where id),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', i.profile_id, 'name', i.legal_name, 'status', i.status, 'code', i.code, 'applied_at', i.applied_at,
        'role', q.role, 'company', q.company_name, 'email', q.email,
        'ic_no', case when adm then i.ic_no end, 'ic_path', case when adm then i.ic_path end, 'bank', case when adm then i.bank_name || ' ' || i.bank_account end,
        'buyers', (select count(*) from public.referrals r where r.introducer_id = i.profile_id and r.status = 'confirmed' and r.until >= public.money_today()))
        order by (i.status = 'pending') desc, i.legal_name)
      from public.introducers i join public.profiles q on q.id = i.profile_id), '[]'),
    'buyers', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'phone', r.phone, 'wants', r.wants, 'source', r.source, 'status', r.status,
        'introducer', i.legal_name, 'introducer_id', i.profile_id, 'until', r.until, 'flag', r.flag, 'token', case when r.status = 'lead' then r.token end,
        'orders', (select count(*) from public.money_orders o where o.referral_id = r.id)) order by (r.status = 'lead') desc, r.created_at desc)
      from public.referrals r join public.introducers i on i.profile_id = r.introducer_id), '[]'));
end $$;

create or replace function public.intro_decide(p_profile uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i public.introducers; c text;
begin
  perform public.money_need_admin();
  select * into i from public.introducers where profile_id = p_profile for update;
  if i.profile_id is null then raise exception 'Application not found'; end if;
  if p_action = 'approve' then
    c := i.code;
    while c is null or exists (select 1 from public.introducers where code = c and profile_id <> i.profile_id) loop
      c := translate(upper(substr(md5(gen_random_uuid()::text), 1, 7)), '01OIL', 'XYZWV');
    end loop;
    update public.introducers set status = 'approved', code = c, approved_at = coalesce(approved_at, now()), decided_name = public.money_who(), note = null where profile_id = i.profile_id;
    -- the name their commission is paid under
    if not exists (select 1 from public.comm_people where profile_id = i.profile_id) then insert into public.comm_people (name, profile_id) values (i.legal_name, i.profile_id); end if;
  elsif p_action in ('refuse', 'suspend') then
    if btrim(coalesce(p_note, '')) = '' then raise exception 'Say why'; end if;
    update public.introducers set status = case when p_action = 'refuse' then 'refused' else 'suspended' end, note = btrim(p_note), decided_name = public.money_who() where profile_id = i.profile_id;
  else raise exception 'Unknown choice'; end if;
  insert into public.notifications (user_id, kind, title, body, link)
  values (i.profile_id, 'intro', case p_action when 'approve' then 'You are approved as an introducer' when 'refuse' then 'Your introducer application was not approved' else 'Your introducer agreement is suspended' end,
          nullif(btrim(p_note), ''), '/referrals');
end $$;

create or replace function public.intro_terms_save(p_terms text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.money_need_admin();
  if btrim(coalesce(p_terms, '')) = '' then raise exception 'The terms cannot be empty'; end if;
  update public.comm_settings set intro_terms = btrim(p_terms, E' \t\r\n'), updated_at = now(), updated_name = public.money_who() where id;
end $$;

-- staff record a walk-in who names an introducer; the buyer still has to press yes on the link
create or replace function public.referral_staff_add(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare i public.introducers; k text := public.intro_phone(p ->> 'phone'); t uuid;
begin
  perform public.money_need_staff();
  select * into i from public.introducers where profile_id = (nullif(p ->> 'introducer', ''))::uuid and status = 'approved';
  if i.profile_id is null then raise exception 'Choose an approved introducer'; end if;
  if btrim(coalesce(p ->> 'name', '')) = '' or k is null then raise exception 'Enter the buyer''s name and phone'; end if;
  if public.intro_existing(k) then raise exception 'This person already has an account or an order: they cannot be claimed'; end if;
  if exists (select 1 from public.referrals where phone_key = k and status = 'confirmed') then raise exception 'This person is already recorded with an introducer'; end if;
  insert into public.referrals (introducer_id, name, phone, phone_key, wants, source, flag)
  values (i.profile_id, btrim(p ->> 'name'), btrim(p ->> 'phone'), k, nullif(btrim(p ->> 'wants'), ''), 'staff', public.intro_flag(i.profile_id, k, null)) returning token into t;
  return t;
end $$;

-- a genuine mistake: an admin sets or removes the introducer of one order, with the reason
create or replace function public.referral_set_order(p_order uuid, p_referral uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.money_orders; r public.referrals;
begin
  perform public.money_need_admin();
  select * into o from public.money_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if btrim(coalesce(p_reason, '')) = '' then raise exception 'Say why'; end if;
  if exists (select 1 from public.comm_lines where order_id = o.id and kind = 'referral' and approved_at is not null) then raise exception 'The referral is approved already: take the approval back first'; end if;
  if p_referral is not null then
    select * into r from public.referrals where id = p_referral and status = 'confirmed';
    if r.id is null then raise exception 'Choose a confirmed buyer'; end if;
  end if;
  update public.money_orders set referral_id = p_referral where id = o.id;
  perform public.money_log(o.id, 'Introducer ' || case when p_referral is null then 'removed' else 'set to the one who introduced ' || r.name end || ': ' || btrim(p_reason));
end $$;

-- ── 6. Open to everyone (no sign-in): the walk-in's form and confirm link ──
create or replace function public.intro_code_name(p_code text) returns text
language sql stable security definer set search_path = public as $$
  select legal_name from public.introducers where code = upper(btrim(p_code)) and status = 'approved' $$;

create or replace function public.referral_lead(p_code text, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare i public.introducers; k text := public.intro_phone(p ->> 'phone'); st text := 'lead';
begin
  select * into i from public.introducers where code = upper(btrim(p_code)) and status = 'approved';
  if i.profile_id is null then raise exception 'This link is not valid'; end if;
  if btrim(coalesce(p ->> 'name', '')) = '' or k is null then raise exception 'Enter your name and phone number'; end if;
  if not coalesce((p ->> 'consent')::boolean, false) then raise exception 'Tick the box so we may contact you'; end if;
  if length(coalesce(p ->> 'name', '')) > 120 or length(coalesce(p ->> 'wants', '')) > 300 then raise exception 'That is too long'; end if;
  if (select count(*) from public.referrals where introducer_id = i.profile_id and source = 'link' and created_at > now() - interval '1 day') >= 30 then
    raise exception 'Too many requests on this link today. Please contact us directly.'; end if;
  if exists (select 1 from public.referrals where introducer_id = i.profile_id and phone_key = k) then return; end if;
  -- someone who is already ours is noted for staff, and the answer on screen is the same (nothing is revealed)
  if public.intro_existing(k) or exists (select 1 from public.referrals where phone_key = k and status = 'confirmed') then st := 'existing'; end if;
  insert into public.referrals (introducer_id, name, phone, phone_key, wants, source, status, flag)
  values (i.profile_id, btrim(p ->> 'name'), btrim(p ->> 'phone'), k, nullif(btrim(p ->> 'wants'), ''), 'link', st, public.intro_flag(i.profile_id, k, null));
  insert into public.notifications (user_id, kind, title, body, link)
    select q.id, 'intro', 'New walk-in request through an introducer', btrim(p ->> 'name') || ' via ' || i.legal_name, '/introducers' from public.profiles q where q.role = 'admin' and q.status = 'active';
end $$;

create or replace function public.referral_confirm_info(p_token uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('name', r.name, 'phone', r.phone, 'introducer', i.legal_name, 'status', r.status)
  from public.referrals r join public.introducers i on i.profile_id = r.introducer_id where r.token = p_token $$;

create or replace function public.referral_confirm(p_token uuid, p_yes boolean) returns text
language plpgsql security definer set search_path = public as $$
declare r public.referrals; i public.introducers; months int;
begin
  select * into r from public.referrals where token = p_token for update;
  if r.id is null or r.status <> 'lead' then raise exception 'This link has been used already or is not valid'; end if;
  if not coalesce(p_yes, false) then update public.referrals set status = 'rejected' where id = r.id; return 'rejected'; end if;
  select * into i from public.introducers where profile_id = r.introducer_id;
  if i.status <> 'approved' then raise exception 'This link is no longer valid'; end if;
  if public.intro_existing(r.phone_key) or exists (select 1 from public.referrals where phone_key = r.phone_key and status = 'confirmed') then
    update public.referrals set status = 'existing' where id = r.id; return 'existing'; end if;
  select referral_months into months from public.comm_settings where id;
  update public.referrals set status = 'confirmed', confirmed_on = public.money_today(), until = (public.money_today() + make_interval(months => months))::date - 1 where id = r.id;
  return 'confirmed';
end $$;

-- ── 7. Who may call what ──
do $$
declare f text;
begin
  foreach f in array array['intro_phone(text)', 'intro_existing(text,uuid)', 'intro_flag(uuid,text,uuid)', 'intro_mask(text)', 'intro_on_activate()', 'intro_link_order()', 'comm_referral(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['intro_apply(jsonb)', 'intro_me()', 'intro_admin()', 'intro_decide(uuid,text,text)', 'intro_terms_save(text)', 'referral_staff_add(jsonb)', 'referral_set_order(uuid,uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['intro_code_name(text)', 'referral_lead(text,jsonb)', 'referral_confirm_info(uuid)', 'referral_confirm(uuid,boolean)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;
