-- 121: a PAW-J stock car also records HOW it was bought: Bid won or One price buy.
-- Before (file 116/117): every stock car was marked "stock". We know a car is ours from the company name, so the type now says only bid or buy.
-- A stock car already in the system has no answer yet, so it is left empty (not guessed): staff fill it in on the car file when they know.

alter table public.car_files alter column purchase_type drop not null;
alter table public.car_files alter column purchase_type drop default;

create or replace function public.car_files_purchase_type() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.purchase_type = 'stock' then new.purchase_type := null; end if;
  -- an order for a dealer is a bid unless it says otherwise (One price buys set 'buy' themselves); only a stock car may be left empty
  if new.purchase_type is null and new.source <> 'stock' then new.purchase_type := 'bid'; end if;
  return new;
end $$;

alter table public.car_files drop constraint if exists car_files_purchase_type_check;
update public.car_files set purchase_type = null where purchase_type = 'stock';
alter table public.car_files add constraint car_files_purchase_type_check check (purchase_type is null or purchase_type in ('bid', 'buy'));

-- the cars that are not stock were set to "bid" before; keep them so
update public.car_files set purchase_type = 'bid' where purchase_type is null and source <> 'stock';

-- a stock car already in the system was won somewhere: ASNET is the One price site (a buy), every other auction house is a bid.
-- Only the ones still empty are filled; staff can change any of them on the car file.
update public.car_files
   set purchase_type = case when upper(coalesce(auction_house, '')) like '%ASNET%' then 'buy' else 'bid' end
 where source = 'stock' and purchase_type is null and result = 'won';
