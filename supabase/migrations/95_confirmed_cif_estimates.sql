-- 95: a dealer's price estimates use the CIF our staff confirmed for them. Safe to run more than once. Run after 94, in the Supabase SQL Editor.
--   a dealer with their own table (My account)  -> their table, as before
--   else, a dealer with a confirmed CIF         -> that amount, except where the CIF rates table charges a percentage
--   everyone else                               -> as in 87: the CIF rates table (a Free dealer plus the normal-rate extra)
-- Each dealer is told only their own amount. Orders and invoices are not changed by this.

create or replace function public.my_fee_table() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles; own jsonb; std jsonb; extra numeric := 0; agreed numeric;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or me.status <> 'active' or me.role not in ('ap_holder', 'staff', 'admin') or not public.session_ok() then return null; end if;
  if me.role = 'ap_holder' then
    select t.tiers into own from public.ap_agent_fee_tiers t where t.user_id = me.id;
    if own is not null then return jsonb_build_object('own', true, 'tiers', own, 'extra', 0); end if;
    select c.cif_jpy into agreed from public.dealer_cif c where c.ap_id = me.id;
  end if;
  select jsonb_agg(jsonb_build_object('upTo', to_jpy, 'fee', value, 'pct', mode = 'percent') order by from_jpy) into std from public.cif_rates where active;
  if me.role = 'ap_holder' and public.effective_tier(me.tier, me.expires_at) = 'free' then
    select normal_extra_jpy into extra from public.money_settings where id;
  end if;
  return jsonb_build_object('own', false, 'tiers', coalesce(std, '[]'::jsonb), 'extra', coalesce(extra, 0), 'confirmed', agreed);
end $$;
revoke all on function public.my_fee_table() from public, anon;
grant execute on function public.my_fee_table() to authenticated;

-- check: every column should say true
select
  not has_function_privilege('anon', 'public.my_fee_table()', 'execute') as closed_to_visitors,
  has_function_privilege('authenticated', 'public.my_fee_table()', 'execute') as open_to_signed_in,
  position('dealer_cif' in (select prosrc from pg_proc where oid = 'public.my_fee_table()'::regprocedure)) > 0 as confirmed_cif_included;
