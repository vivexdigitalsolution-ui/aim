-- 162: TC-web (TAA / CAA and the other AA auction houses) is a third car source, next to 'uss' and 'asnet'. Safe to run again.
--   scrape_targets.source may now also be 'tcweb' (the models the TC-web scraper reads; one target per model, lot_type 'bid' = AA auction cars and AA One-Priced cars).
--   lots.source and one_price_lots.source have no such check, so TC-web cars are saved with source = 'tcweb' as they are.
alter table public.scrape_targets drop constraint if exists scrape_targets_source_check;
alter table public.scrape_targets add constraint scrape_targets_source_check check (source in ('uss', 'asnet', 'tcweb'));
