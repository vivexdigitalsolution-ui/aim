-- 160: Partner is AIM in white. Both versions have every screen and sell both plans.
-- Partner keeps its own membership rules (trial, renewal, Pro price). Its own price is for Pro only: Business sells at the list price.
-- Safe to run again.

-- membership_give: change only the two price lines of the live function
do $patch$
declare def text := pg_get_functiondef('public.membership_give(jsonb, boolean)'::regprocedure);
  old_first text := 'then coalesce(ver.first_price, coalesce(ver.month_price, pl.price_month) * v_months)';
  old_month text := 'else coalesce(ver.month_price, pl.price_month) end';
  new_first text := 'then coalesce(case when v_plan = ''member'' then ver.first_price end, coalesce(case when v_plan = ''member'' then ver.month_price end, pl.price_month) * v_months)';
  new_month text := 'else coalesce(case when v_plan = ''member'' then ver.month_price end, pl.price_month) end';
begin
  if position(new_first in def) > 0 then return; end if;
  if position(old_first in def) = 0 or position(old_month in def) = 0 then raise exception 'membership_give is not the expected version: nothing was changed'; end if;
  execute replace(replace(def, old_first, new_first), old_month, new_month);
end $patch$;

with changed as (
  update public.version_settings
     set plans_for_sale = array['member', 'partner'], tools = array['today', 'margin', 'explorer', 'history', 'buylist', 'preferences', 'requests', 'alerts'], updated_at = now(), updated_name = 'System'
   where version = 'partner' and (not plans_for_sale @> array['member', 'partner'] or not coalesce(tools, '{}') @> array['today', 'margin', 'explorer', 'history', 'buylist', 'preferences', 'requests', 'alerts'])
  returning 1
)
insert into public.membership_events (actor_name, event, detail) select 'System', 'settings', 'Partner now has the same screens and plans as AIM' from changed;

select 'ready' as partner_same_as_aim;
