-- 146: when a bid is lost, the price it went up to is kept (typed on step 2 of Car progress).
-- Safe to run twice.
alter table public.car_files add column if not exists lost_price_jpy numeric check (lost_price_jpy is null or lost_price_jpy >= 0);
notify pgrst, 'reload schema';
select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'car_files' and column_name = 'lost_price_jpy') as lost_price_ready;
