-- 116: how a car was bought, and the real purchase date
-- Bid date = purchase date (a won bid, or a One price buy that we submitted).
-- auction_due already holds the payment deadline to the auction house (USS, TAA, ASNET ...).

alter table public.car_files add column if not exists purchase_type text not null default 'bid';
alter table public.car_files drop constraint if exists car_files_purchase_type_check;
alter table public.car_files add constraint car_files_purchase_type_check check (purchase_type in ('bid', 'buy', 'stock'));   -- bid won / One price buy / PAW-J stock

update public.car_files set purchase_type = 'stock' where source = 'stock';

-- a stock file is always 'stock'; the rest start as 'bid' and staff can change it to 'buy' (One price)
create or replace function public.car_files_purchase_type() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.source = 'stock' then new.purchase_type := 'stock'; end if;      -- it stays 'stock' after the car is sold
  return new;
end $$;
drop trigger if exists car_files_purchase_type_trg on public.car_files;
create trigger car_files_purchase_type_trg before insert or update on public.car_files for each row execute function public.car_files_purchase_type();

-- the files made without a bid got "now" as the purchase date when they were imported:
-- use the auction date instead (noon, Malaysia time)
update public.car_files
   set won_at = ((auction_date + time '12:00') at time zone 'Asia/Kuala_Lumpur')
 where result = 'won' and bid_id is null and auction_date is not null
   and (won_at at time zone 'Asia/Kuala_Lumpur')::date = (created_at at time zone 'Asia/Kuala_Lumpur')::date
   and auction_date < (created_at at time zone 'Asia/Kuala_Lumpur')::date;
