-- 114: the Daily list leaves cars without a saved docket IN by default. Only about 11 of 4,300 good open cars have a saved docket, so asking for one left the list empty.
--   The Recommend list now guesses a docket when exactly one fits (staff save them with one press). Run in the SQL Editor. Safe to run again.
alter table public.auto_pick_settings alter column need_docket set default false;
update public.auto_pick_settings set need_docket = false;
select need_docket from public.auto_pick_settings;
