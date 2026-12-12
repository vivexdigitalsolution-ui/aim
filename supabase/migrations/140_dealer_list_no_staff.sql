-- 140: staff logins are not dealers. Every login got a dealer record, so staff (Dery, Elvis, Hanafi, Yeo, Yumi, Shira, PAW-Japan, Public Auto World ...) showed in the dealer list
-- of the car file. The list now leaves out any login whose role is a staff role. Same function as in 99 with one more condition.
-- Run after 139. Safe to run twice.
create or replace function public.jp_dealers() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'ap_id', d.profile_id, 'name', d.name,
      'phone', coalesce(nullif(btrim(d.phone), ''), nullif(btrim(d.whatsapp), '')),
      'sees_won_price', coalesce(t.sees_won_price, false), 'deposit_pct', m.deposit_pct, 'cif_jpy', c.cif_jpy, 'cif_confirmed_at', c.confirmed_at,
      'companies', (select count(*) from public.dealer_companies x where x.dealer_id = d.id and x.active)) order by lower(d.name))
    from public.dealers d left join public.profiles p on p.id = d.profile_id
      left join public.dealer_terms t on t.ap_id = d.profile_id left join public.dealer_money m on m.ap_id = d.profile_id left join public.dealer_cif c on c.ap_id = d.profile_id
    where d.profile_id is null or (p.status = 'active' and p.role not in ('admin', 'staff', 'manager', 'accounts', 'marketing', 'japan'))), '[]'::jsonb);
end $$;
revoke all on function public.jp_dealers() from public, anon;
grant execute on function public.jp_dealers() to authenticated;
select to_regprocedure('public.jp_dealers()') is not null as jp_dealers_ready;
