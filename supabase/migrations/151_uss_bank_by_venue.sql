-- 151: USS has a different bank account per venue. The two accounts saved in 142 are Nagoya's but were saved for "all venues",
-- so they were offered for Yokohama too. Move them to USS Nagoya and add Yokohama's car statement account (from the invoice of 29 Sep 2026).
-- Tokyo has none yet: add it on Payables > Payees from a Tokyo invoice. Run after 150. Safe to run twice.
update public.pay_banks b set venue_id = v.id
  from public.pay_venues v join public.pay_payees p on p.id = v.payee_id
  where p.name = 'USS' and v.name = 'USS Nagoya' and b.payee_id = p.id and b.venue_id is null and b.account_no in ('2026385', '7345633');

insert into public.pay_banks (payee_id, venue_id, purpose, bank_name, branch, account_type, account_no, account_name)
  select p.id, v.id, 'Car statement', 'MUFG', 'すずかぜ支店', 'Current', '1888984', 'カ）ユーエスエス ヨコハマカイジョウ'
  from public.pay_payees p join public.pay_venues v on v.payee_id = p.id and v.name = 'USS Yokohama'
  where p.name = 'USS' and not exists (select 1 from public.pay_banks b where b.payee_id = p.id and b.account_no = '1888984');

select v.name as venue, b.purpose, b.branch, b.account_no from public.pay_banks b join public.pay_payees p on p.id = b.payee_id left join public.pay_venues v on v.id = b.venue_id where p.name = 'USS' order by 1, 2;
