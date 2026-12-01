// The words and sums of the Membership screens. Who may do what, and every date that is saved, is decided by the database (update 74).
export const MEMBERSHIP_MISSING = 'Membership is not set up yet: run database update 74 (supabase/migrations/74_membership_staff.sql) in the Supabase SQL editor.'
export const isMissing = (e: any) => !!e && /PGRST20[25]|42P01|42883|does not exist|could not find/i.test(`${e.code || ''} ${e.message || ''}`)

export const PAY_METHODS: Record<string, string> = { bank: 'Bank transfer', cash: 'Cash', cheque: 'Cheque', other: 'Other' }
export const FEATURE_ROWS: { key: string; label: string; note?: string }[] = [
  { key: 'feature_search', label: 'Feature and seat colour search' },
  { key: 'price_history', label: 'Full price history' },
  { key: 'margin_tools', label: 'Margin tools and market explorer', note: 'Market figures need more data' },
  { key: 'buy_list', label: 'Own buy list and alerts' },
  { key: 'priority_requests', label: 'Priority and pre-sold requests' },
]
export const COMING_LATER: [string, string, string, string][] = [
  ['Lower agent fee', '—', 'Lower', 'Lowest'], ['Catalogues', '1', '10', 'No limit'], ['Inventory cars', '5', '50', '200'],
]

const MYT = 'Asia/Kuala_Lumpur'
export const dayOf = (iso?: string | null) => (iso ? new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: MYT }) : '—')
/** A date column ('2026-12-01'), shown as it is. */
export const dayPlain = (d?: string | null) => (d ? new Date(d + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }) : '—')
export const todayMyt = () => new Date().toLocaleDateString('en-CA', { timeZone: MYT })
export const rm = (n: unknown) => 'RM' + Number(n || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
export const rmShort = (n: unknown) => 'RM' + Number(n || 0).toLocaleString('en-US')

export interface MemberRow {
  id: string; name: string; contact: string; status: string; plan: 'free' | 'member' | 'partner'; running: boolean
  how: string; ends: string | null; daysLeft: number | null; endingSoon: boolean; source: string | null; last: any | null
}

/** One dealer, as the Members list shows them. `payments` are this dealer's, newest first. */
export function memberRow(p: any, state: any, payments: any[], planName: (id: string) => string, trialOn: boolean, now = Date.now()): MemberRow {
  const ends: string | null = p.expires_at || null
  const over = !!ends && new Date(ends).getTime() <= now
  const plan = (over ? 'free' : p.tier || 'member') as MemberRow['plan']
  const running = plan !== 'free'
  const last = payments.find((m) => !m.cancelled_at) || null
  const daysLeft = running && ends ? Math.max(0, Math.ceil((new Date(ends).getTime() - now) / 86400_000)) : null
  let how: string
  if (running) {
    how = state?.source === 'trial' ? 'Trial' : state?.source === 'paid' ? (last?.launch_offer ? 'Paid · launch offer' : 'Paid') : state?.source === 'gift' ? 'Free time' : 'Set earlier, no record'
  } else if (p.tier && p.tier !== 'free' && over) how = `${planName(p.tier)} ended ${dayOf(ends)}`
  else if (p.status === 'pending') how = 'Waiting for approval'
  else if (p.status === 'suspended') how = 'Suspended'
  else if (state?.trial_started_at) how = 'Trial used'
  else if (state?.had_plan || payments.length) how = 'Had a plan before'
  else how = trialOn ? 'Trial not started: waiting for sign-in' : '—'
  return {
    id: p.id, name: p.company_name || p.contact_name || p.email || '—', contact: [p.contact_name, p.phone, p.email].filter(Boolean).join(' · '),
    status: p.status, plan, running, how, ends: running ? ends : null, daysLeft, endingSoon: daysLeft != null && daysLeft <= 7, source: running ? state?.source || null : null, last,
  }
}
