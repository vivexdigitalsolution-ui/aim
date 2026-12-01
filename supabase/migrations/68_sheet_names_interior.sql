-- 68: two things read from the auction sheet and the photos, for both car tables.
--   sheet_info      the sheet's own maker, model and grade in Japanese with English beside them, and its model code:
--                   {"maker":{"ja":"トヨタ","en":"Toyota"},"model":{...},"grade":{...},"model_code":"3BA-AGH40W"}
--                   shown on the car page, so a docket can be chosen by hand without reading the Japanese sheet.
--   interior_color  the seat colour: 'Black', two tone 'Red / Black', or 'Unknown' (the cabin photo was looked at and
--                   the colour could not be told). Empty = not looked at.
-- Safe to run again.

alter table public.lots add column if not exists sheet_info jsonb;
alter table public.lots add column if not exists interior_color text;
alter table public.one_price_lots add column if not exists sheet_info jsonb;
alter table public.one_price_lots add column if not exists interior_color text;
