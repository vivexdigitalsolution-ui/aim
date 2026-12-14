-- One docket for a group of the same car, and English names for USS grades written in Japanese.
-- 1 grade names (the English shows in grade, the Japanese is kept in grade_ja)   2 the group choices   3 the functions staff use.
-- The group of a car is worked out by packages/core carGroup.ts, in the app and in the scraper.

-- 1 grade names
alter table public.one_price_lots add column if not exists grade_ja text;

create table if not exists public.grade_names (
  maker_code text not null, car_code text not null, ja text not null, en text not null,
  how text not null default 'auto' check (how in ('auto', 'staff')),
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (maker_code, car_code, ja)
);

-- a car saved with a Japanese grade shows the English name at once when the name is already known
create or replace function public.one_price_grade_english() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.grade ~ '[ぁ-ヿ㐀-鿿ｦ-ﾟ]' then
    new.grade_ja := new.grade;
    new.grade := coalesce((select en from grade_names where maker_code = new.maker_code and car_code = new.car_code and ja = new.grade), new.grade);
  end if;
  return new;
end $$;
drop trigger if exists one_price_grade_english on public.one_price_lots;
create trigger one_price_grade_english before insert or update of grade on public.one_price_lots
  for each row execute function public.one_price_grade_english();

update public.one_price_lots set grade_ja = grade where grade_ja is null and grade ~ '[ぁ-ヿ㐀-鿿ｦ-ﾟ]';

-- 2 the group choices
create table if not exists public.docket_groups (
  key text primary key,
  docket_id uuid not null references public.custom_dockets(id) on delete cascade,
  maker_code text, car_code text, label text,
  chosen_by uuid, chosen_name text, chosen_at timestamptz not null default now()
);

alter table public.grade_names enable row level security;
alter table public.docket_groups enable row level security;
drop policy if exists grade_names_staff on public.grade_names;
create policy grade_names_staff on public.grade_names for select to authenticated using (public.is_staff());
drop policy if exists docket_groups_staff on public.docket_groups;
create policy docket_groups_staff on public.docket_groups for select to authenticated using (public.is_staff());
revoke all on public.grade_names, public.docket_groups from anon, authenticated;
grant select on public.grade_names, public.docket_groups to authenticated;

-- 3 the functions. Writes go only through these (and the scraper).
create or replace function public.may_set_dockets() returns boolean
language sql stable security definer set search_path = public as $$
  select public.staff_in(array['cars', 'calculator', 'offer', 'docket'])
$$;

-- a docket a person chose for one car: a group never writes over it
create or replace function public.docket_own(p_reason text) returns boolean
language sql immutable as $$
  select coalesce(p_reason ~* '^(chosen by staff|confirmed by staff|staff:)', false)
$$;

-- p_cars: [{kind: 'bid'|'op', id, age_months, duty_myr, duty_after_matang_myr, matang_from}]. p_take: the car on screen, which follows the group even if it had its own.
create or replace function public.docket_group_save(p_key text, p_docket uuid, p_info jsonb, p_cars jsonb, p_take uuid default null) returns integer
language plpgsql security definer set search_path = public as $$
declare c jsonb; v_id uuid; n integer := 0;
begin
  if not may_set_dockets() then raise exception 'You may not set dockets.'; end if;
  if coalesce(p_key, '') = '' or not exists (select 1 from custom_dockets where id = p_docket) then raise exception 'Choose a docket.'; end if;
  insert into docket_groups (key, docket_id, maker_code, car_code, label, chosen_by, chosen_name, chosen_at)
  values (p_key, p_docket, p_info->>'maker_code', p_info->>'car_code', left(p_info->>'label', 200), auth.uid(), (select coalesce(nullif(contact_name, ''), email) from profiles where id = auth.uid()), now())
  on conflict (key) do update set docket_id = excluded.docket_id, label = excluded.label, chosen_by = excluded.chosen_by, chosen_name = excluded.chosen_name, chosen_at = excluded.chosen_at;

  for c in select * from jsonb_array_elements(coalesce(p_cars, '[]'::jsonb)) loop
    v_id := (c->>'id')::uuid;
    if c->>'kind' = 'op' then
      update one_price_lots set docket_id = p_docket, docket_status = 'confirmed', docket_reason = 'group choice',
        age_months = (c->>'age_months')::int, duty_myr = (c->>'duty_myr')::numeric, duty_after_matang_myr = (c->>'duty_after_matang_myr')::numeric, matang_from = (c->>'matang_from')::date
      where id = v_id and (v_id is not distinct from p_take or not docket_own(docket_reason));
      if found then n := n + 1; end if;
    else
      if not exists (select 1 from lots where id = v_id) then continue; end if;
      if v_id is distinct from p_take and exists (select 1 from lot_docket_decisions where lot_id = v_id and docket_own(reason)) then continue; end if;
      insert into lot_docket_decisions (lot_id, status, docket_id, reason, decided_at) values (v_id, 'confirmed', p_docket, 'group choice', now())
      on conflict (lot_id) do update set status = 'confirmed', docket_id = excluded.docket_id, reason = excluded.reason, decided_at = excluded.decided_at;
      if c->>'duty_myr' is null then
        delete from lot_costs where lot_id = v_id;
      else
        insert into lot_costs (lot_id, docket_id, age_months, duty_myr, duty_after_matang_myr, matang_from, updated_at)
        values (v_id, p_docket, (c->>'age_months')::int, (c->>'duty_myr')::numeric, (c->>'duty_after_matang_myr')::numeric, (c->>'matang_from')::date, now())
        on conflict (lot_id) do update set docket_id = excluded.docket_id, age_months = excluded.age_months, duty_myr = excluded.duty_myr,
          duty_after_matang_myr = excluded.duty_after_matang_myr, matang_from = excluded.matang_from, updated_at = excluded.updated_at;
      end if;
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- stop using a group's docket: the cars that follow it lose the docket and the duty. A car with its own choice keeps it.
create or replace function public.docket_group_stop(p_key text, p_cars jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare c jsonb; v_id uuid; n integer := 0;
begin
  if not may_set_dockets() then raise exception 'You may not set dockets.'; end if;
  delete from docket_groups where key = p_key;
  for c in select * from jsonb_array_elements(coalesce(p_cars, '[]'::jsonb)) loop
    v_id := (c->>'id')::uuid;
    if c->>'kind' = 'op' then
      update one_price_lots set docket_id = null, docket_status = null, docket_reason = null, age_months = null, duty_myr = null, duty_after_matang_myr = null, matang_from = null
      where id = v_id and docket_reason = 'group choice';
      if found then n := n + 1; end if;
    else
      delete from lot_docket_decisions where lot_id = v_id and reason = 'group choice';
      if found then delete from lot_costs where lot_id = v_id; n := n + 1; end if;
    end if;
  end loop;
  return n;
end $$;

-- "only this car" on a One price car (bidding cars are saved by the app as before)
create or replace function public.docket_one_price_save(p_id uuid, p_docket uuid, p_cost jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not may_set_dockets() then raise exception 'You may not set dockets.'; end if;
  if not exists (select 1 from custom_dockets where id = p_docket) then raise exception 'Choose a docket.'; end if;
  update one_price_lots set docket_id = p_docket, docket_status = 'confirmed', docket_reason = 'chosen by staff',
    mfg_month = coalesce((p_cost->>'mfg_month')::int, mfg_month), age_months = (p_cost->>'age_months')::int, duty_myr = (p_cost->>'duty_myr')::numeric, duty_after_matang_myr = (p_cost->>'duty_after_matang_myr')::numeric, matang_from = (p_cost->>'matang_from')::date
  where id = p_id;
  if not found then raise exception 'That car is not listed any more.'; end if;
end $$;

-- staff name a grade. p_moves: [{from, to}] group keys that change with the name.
create or replace function public.grade_name_save(p_maker text, p_car text, p_ja text, p_en text, p_moves jsonb default '[]'::jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare v_en text := upper(btrim(regexp_replace(coalesce(p_en, ''), '\s+', ' ', 'g'))); m jsonb; n integer;
begin
  if not may_set_dockets() then raise exception 'You may not name grades.'; end if;
  if v_en = '' or v_en ~ '[ぁ-ヿ㐀-鿿ｦ-ﾟ]' or length(v_en) > 120 then raise exception 'Type the English name.'; end if;
  insert into grade_names (maker_code, car_code, ja, en, how, updated_at, updated_by) values (p_maker, p_car, p_ja, v_en, 'staff', now(), auth.uid())
  on conflict (maker_code, car_code, ja) do update set en = excluded.en, how = 'staff', updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  update one_price_lots set grade = v_en where maker_code = p_maker and car_code = p_car and grade_ja = p_ja;
  get diagnostics n = row_count;
  for m in select * from jsonb_array_elements(coalesce(p_moves, '[]'::jsonb)) loop
    update docket_groups set key = m->>'to' where key = m->>'from' and not exists (select 1 from docket_groups g where g.key = m->>'to');
  end loop;
  return n;
end $$;

revoke all on function public.may_set_dockets(), public.docket_group_save(text, uuid, jsonb, jsonb, uuid), public.docket_group_stop(text, jsonb), public.docket_one_price_save(uuid, uuid, jsonb), public.grade_name_save(text, text, text, text, jsonb), public.one_price_grade_english() from public, anon;
grant execute on function public.may_set_dockets(), public.docket_group_save(text, uuid, jsonb, jsonb, uuid), public.docket_group_stop(text, jsonb), public.docket_one_price_save(uuid, uuid, jsonb), public.grade_name_save(text, text, text, text, jsonb) to authenticated;
