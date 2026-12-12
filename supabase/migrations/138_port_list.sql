-- 138: the Port listing page: every open won car with what its port step still needs. Run after 137. Safe to run twice.
create or replace function public.port_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_japan_desk() then raise exception 'Staff only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by (x ->> 'deposit_in') desc, x ->> 'no') from (
    select jsonb_build_object('id', f.id, 'no', f.no, 'brand', f.brand, 'model', f.model, 'mfg_year', f.mfg_year, 'party_name', f.party_name, 'source', f.source, 'ap_id', f.ap_id,
        'deposit_in', exists (select 1 from public.order_updates u where u.file_id = f.id and u.round = f.round and u.stage = 'deposit_paid') or coalesce(f.deposit_jpy, -1) = 0 or f.source = 'stock',
        'at_port_on', (select max(u.created_at) from public.order_updates u where u.file_id = f.id and u.round = f.round and u.stage = 'at_port'),
        'status', public.port_status(f.id),
        'vessel', s.vessel, 'etd', s.etd, 'etd_month', s.etd_month, 'eta', s.eta, 'eta_month', s.eta_month) as x
      from public.car_files f left join public.car_shipments s on s.file_id = f.id
     where f.result = 'won' and f.closed_at is null) q), '[]'::jsonb);
end $$;
revoke all on function public.port_list() from public, anon;
grant execute on function public.port_list() to authenticated;
notify pgrst, 'reload schema';
select to_regprocedure('public.port_list()') is not null as port_list_ready;      -- the function itself checks for a signed-in staff member, so it is not called here
