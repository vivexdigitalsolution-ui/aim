import type { Plan, Feature } from './useAuth'

export interface MyPayment { plan: string; amount: number; received_on: string; method: string; period_from: string; period_to: string; receipt?: string | null; tax?: number | null; tax_name?: string | null }
export interface Waiting { bill_id: string; plan: string; period: string; amount: number; status: string; at: string }
export interface Quote { amount: number; offer: boolean; from: string; to: string; starts_now: boolean; on_trial: boolean; online: boolean; base?: number; tax?: number; tax_on?: boolean; tax_name?: string; tax_rate?: number; tax_mode?: 'add' | 'included'; upgrade?: boolean; now_plan?: string; gross?: number; credit?: number; credit_exceeds?: boolean; months?: number; first?: boolean }
/** The rules of the dealer's version, AIM or Partner (database update 88). */
export interface VersionRules { version: 'aim' | 'partner'; trial_on: boolean; trial_days: number; trial_end: 'free' | 'suspend'; plans_for_sale: string[]; yearly_on: boolean; first_months: number; first_price: number | null; month_price: number | null; renewal_needs_car: boolean; cars_needed: number; no_car_action: 'suspend' | 'free' }
export interface Renewal { first: boolean; needs_car: boolean; cars_needed: number; cars: number; period_from: string | null; period_to: string | null; allowed: boolean; can_renew: boolean; no_car_action: 'suspend' | 'free' }
export interface TaxRule { name: string; rate: number; mode: 'add' | 'included' }

/** The dealer's own membership: how the plan started (trial or paid), their payments, and the WhatsApp number staff set for upgrades. */
export function useMembership() {
  const db = useDb()
  const { profile, user, planNow, planLabel, planOf, plans } = useAuth()
  const { isPartner } = useLook()
  const source = useState<string | null>('mship-source', () => null)
  const payments = useState<MyPayment[]>('mship-payments', () => [])
  const whatsapp = useState<string | null>('mship-wa', () => null)
  const online = useState('mship-online', () => false)
  const waiting = useState<Waiting[]>('mship-waiting', () => [])
  const tax = useState<TaxRule | null>('mship-tax', () => null)
  const loaded = useState('mship-loaded', () => false)
  const rules = useState<VersionRules | null>('mship-rules', () => null)
  const renewal = useState<Renewal | null>('mship-renewal', () => null)
  const owner = useState('mship-owner', () => '')

  /** Before updates 75 and 76 are run the calls fail: the screens then still work, without trial details and the button. */
  async function load(force = false) {
    if (loaded.value && !force && owner.value === (user.value?.id || '')) return
    const [m, w] = await Promise.all([db.rpc('my_membership'), db.rpc('plan_contact')])
    if (!m.error && m.data) { source.value = (m.data as any).source ?? null; payments.value = (m.data as any).payments || []; online.value = !!(m.data as any).online; tax.value = (m.data as any).tax || null; waiting.value = (m.data as any).waiting || []; rules.value = (m.data as any).rules || null; renewal.value = (m.data as any).renewal || null }
    if (!w.error) whatsapp.value = (w.data as string | null) || null
    loaded.value = true; owner.value = user.value?.id || ''
  }

  const endsAt = computed(() => (planNow.value !== 'free' && profile.value?.expires_at ? new Date(profile.value.expires_at) : null))
  const onTrial = computed(() => source.value === 'trial' && !!endsAt.value && endsAt.value.getTime() > Date.now())
  const daysLeft = computed(() => (endsAt.value ? Math.max(0, Math.ceil((endsAt.value.getTime() - Date.now()) / 86400000)) : 0))
  /** What the price line says about tax: nothing while tax is off. */
  const taxNote = computed(() => (tax.value ? (tax.value.mode === 'add' ? `+ ${Number(tax.value.rate)}% ${tax.value.name}` : `includes ${Number(tax.value.rate)}% ${tax.value.name}`) : ''))
  const day = (d: string | Date | null | undefined) => (d ? new Date(d).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' }) : '')
  const money = (n: number | string) => Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 })

  /** The lowest plan that has the feature, to say which plan opens it. */
  const planWith = (f: Feature): Plan | undefined => [...plans.value].sort((a, b) => a.sort - b.sort).find((p) => p.id !== 'free' && p.features.includes(f))

  // what this dealer's version sells, and for how much. Before database update 88 there are no rules: everything as listed.
  const sold = (id: string) => id === 'free' || !rules.value || rules.value.plans_for_sale.includes(id)
  const yearly = computed(() => rules.value?.yearly_on !== false)
  // a version's own prices are for Pro; Business sells at its list price
  const monthPrice = (p: Plan) => Number((p.id === 'member' ? rules.value?.month_price : null) ?? p.price_month)
  /** The first subscription when it differs from a normal month (Partner: 2 months at once). */
  function firstPeriod(p: Plan): { months: number; price: number } | null {
    const r = rules.value
    if (!r || !renewal.value?.first || p.id === 'free' || !sold(p.id)) return null
    const price = Number((p.id === 'member' ? r.first_price : null) ?? monthPrice(p) * r.first_months)
    return r.first_months > 1 || price !== monthPrice(p) ? { months: r.first_months, price } : null
  }
  /** Renewal is shut until a car is bought in the period. */
  const renewBlocked = computed(() => !!renewal.value && !renewal.value.can_renew)
  const carWords = (n: number) => `${n} car${n === 1 ? '' : 's'}`

  /** The WhatsApp link with the message already written. Null when staff have not set a number. */
  function whatsappLink(plan: Plan, keep = false, period: 'month' | 'year' = 'month') {
    if (!whatsapp.value) return null
    const first = firstPeriod(plan)
    const price = plan.price_month > 0 ? (period === 'year' && yearly.value ? ` (RM${money(plan.price_year)} a year)` : first ? ` (RM${money(first.price)} for the first ${first.months} months)` : ` (RM${money(monthPrice(plan))} a month)`) : ''
    const lines = [`Hi, I would like to ${keep ? 'keep' : 'upgrade to'} ${plan.name}${price}.`, profile.value?.company_name ? `Company: ${profile.value.company_name}.` : '', user.value?.email ? `Email: ${user.value.email}` : '']
    return `https://wa.me/${whatsapp.value}?text=${encodeURIComponent(lines.filter(Boolean).join(' '))}`
  }

  /** Which version is paying: AIM or Partner (lite). It follows the dealer's account, not the address of the site. */
  const appName = () => (isPartner.value ? 'lite' : 'aim')

  /** What the dealer would pay and from when, worked out by the database. */
  async function quote(plan: string, period: 'month' | 'year'): Promise<Quote> {
    const { data, error } = await db.rpc('my_quote', { p_plan: plan, p_period: period })
    if (error) throw new Error(error.message)
    return data as Quote
  }
  /** Makes the Billplz bill and gives back the page to pay on. */
  async function startPayment(plan: string, period: 'month' | 'year'): Promise<string> {
    const { data, error } = await db.functions.invoke('billplz', { body: { action: 'checkout', plan, period, app: appName() } })
    if (error) { let msg = error.message; try { const j = await (error as any).context?.json?.(); if (j?.error) msg = j.error } catch { /* keep the generic message */ } throw new Error(msg) }
    if (!(data as any)?.url) throw new Error('The payment page could not be opened. Please try again.')
    return (data as any).url as string
  }
  /** Asks the server whether a bill was paid (it asks Billplz), and refreshes the plan. */
  async function checkPayment(billId: string): Promise<{ state: 'applied' | 'review' | 'unpaid' | 'unknown'; to: string | null }> {
    const { data, error } = await db.functions.invoke('billplz', { body: { action: 'check', bill_id: billId } })
    if (error) throw new Error('We could not check the payment just now. Please try again in a minute.')
    return data as any
  }
  const { loadProfile } = useAuth()
  async function refresh() { await loadProfile(); await load(true); await useFeeTable().load().catch(() => {}) }      // a new plan can change the fee

  /** The plan ends within a week and is paid (not a trial): time to renew. */
  const renewSoon = computed(() => !!endsAt.value && !onTrial.value && planNow.value !== 'free' && endsAt.value.getTime() - Date.now() < 7 * 86400000)

  return { rules, renewal, sold, yearly, monthPrice, firstPeriod, renewBlocked, carWords, taxNote, tax, online, waiting, quote, startPayment, checkPayment, refresh, renewSoon, source, payments, whatsapp, loaded, load, endsAt, onTrial, daysLeft, day, money, planWith, whatsappLink, planNow, planLabel, planOf, plans, profile }
}
