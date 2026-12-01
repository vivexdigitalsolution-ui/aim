-- 70: columns for the feature dictionary. Run after 69.
-- Later the same day the 2-car wait was dropped ("direct add it"): a new word is now saved with confirmed = true and counts at
-- once; first_car and first_ref are not used. To switch a wrong word off: set active to false. The text below is the earlier rule.
-- 70 (earlier rule): a new dictionary word counts only after it was on 2 DIFFERENT cars (agreed 1 Dec 2026).
-- A new word is saved PENDING (confirmed = false) and shown on no car. A word copied wrongly from a sheet ("Penthouse" for
-- "ventilation") hardly ever comes twice. When the same words are on a second car they are confirmed: both cars get the
-- feature, and from then on the code finds them itself.
--   To accept a one-off at once: set confirmed to true (cars read from then on show it).
--   To stop a wrong entry: set active to false (do not delete the row, or it would be noted again).
--   To rename one: change label (cars read from then on show the new name).
-- Safe to run again.

alter table public.feature_dictionary add column if not exists confirmed boolean not null default false;
alter table public.feature_dictionary add column if not exists first_car text;      -- which car it was first on (chassis or listing key): one car counts once
alter table public.feature_dictionary add column if not exists first_ref text;      -- "lots:<id>" or "one_price_lots:<id>": that car gets the feature when confirmed
