-- History price page timed out ("canceling statement due to statement timeout") when a make and model were typed:
-- the page looks for the typed words anywhere in the make and model, which read all ~100,000 rows every time.
-- A text-search (trigram) index lets the database jump straight to the matching rows. Safe to run again.
create extension if not exists pg_trgm with schema extensions;
create index if not exists lot_history_brand_trgm on public.lot_history using gin (brand extensions.gin_trgm_ops);
create index if not exists lot_history_model_trgm on public.lot_history using gin (model extensions.gin_trgm_ops);
analyze public.lot_history;
