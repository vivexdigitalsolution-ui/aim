-- 76: what a dealer may see of their own membership (the My membership and Plans screens)
--   source   : 'trial' | 'paid' | 'gift' | null  (how the current plan started)
--   payments : only their own, only the ones not cancelled; no staff notes, no bank reference, no cancel reasons
-- Dealers still cannot read membership_state or membership_payments directly. Safe to run again.

create or replace function public.my_membership() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'source', (select ms.source from public.membership_state ms where ms.ap_id = auth.uid()),
    'trial_started_at', (select ms.trial_started_at from public.membership_state ms where ms.ap_id = auth.uid()),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('plan', p.plan, 'amount', p.amount, 'received_on', p.received_on, 'method', p.method,
                                                              'period_from', p.period_from, 'period_to', p.period_to)
                                           order by p.received_on desc, p.recorded_at desc)
                            from public.membership_payments p where p.ap_id = auth.uid() and p.cancelled_at is null), '[]'::jsonb))
$$;
revoke all on function public.my_membership() from public, anon;
grant execute on function public.my_membership() to authenticated;
