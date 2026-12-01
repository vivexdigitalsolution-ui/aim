-- 69: the feature dictionary that grows. When a sheet reading finds a written feature the code does not know, its printed
-- words are saved here with the English name. From then on the code finds those words itself on every car, under that name.
--   To stop a wrong entry: set active to false (do not delete the row, or it would be learned again).
--   To rename one: change label (cars read from then on show the new name).
-- Safe to run again.

create table if not exists public.feature_dictionary (
  word text primary key,                       -- the printed words, e.g. リアバンパーステップガード
  key text not null,                           -- the feature it is, e.g. x:rear_bumper_step_guard
  label text not null,                         -- the name shown, e.g. Rear bumper step guard
  grp text not null default 'Other',
  active boolean not null default true,
  added_at timestamptz not null default now()
);

alter table public.feature_dictionary enable row level security;
drop policy if exists feature_dictionary_read on public.feature_dictionary;
create policy feature_dictionary_read on public.feature_dictionary for select to authenticated using (true);
drop policy if exists feature_dictionary_staff on public.feature_dictionary;
create policy feature_dictionary_staff on public.feature_dictionary for all to authenticated using (public.is_staff()) with check (public.is_staff());
revoke all on public.feature_dictionary from anon;
grant select, insert, update, delete on public.feature_dictionary to authenticated;
