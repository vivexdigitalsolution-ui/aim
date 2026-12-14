-- 154: all the USS venues under the USS payee (the list on the USS site). Run in the Supabase SQL Editor. Safe to run again.
-- USS Nagoya, USS Tokyo and USS Yokohama are already there ("Nagoya & Hokuriku" on the USS list is USS Nagoya).
-- Member number, payment term and bank account are left empty: a venue without its own term uses the USS term.
insert into public.pay_venues (payee_id, name)
select p.id, x.name
  from public.pay_payees p
 cross join (values ('USS Sapporo'), ('USS Tohoku'), ('USS Gunma'), ('JAA'), ('USS Saitama'), ('USS Niigata'), ('USS Shizuoka'), ('USS R-Nagoya'), ('USS Osaka'),
                    ('USS Kobe'), ('HAA Kobe'), ('USS Okayama'), ('USS Fukuoka'), ('USS Kyushu')) as x(name)
 where p.name = 'USS'
   and not exists (select 1 from public.pay_venues v where v.payee_id = p.id and lower(btrim(v.name)) = lower(x.name));

select v.name as venue, v.member_no from public.pay_venues v join public.pay_payees p on p.id = v.payee_id where p.name = 'USS' order by v.name;
