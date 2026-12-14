export interface Profile {
  id: string; role: 'admin' | 'staff' | 'manager' | 'accounts' | 'ap_holder' | 'customer' | 'japan' | 'marketing' | 'distributor'; status: 'pending' | 'active' | 'suspended'
  expires_at?: string | null
  company_name: string | null; contact_name: string | null; phone: string | null; whatsapp: string | null
  email: string | null; address: string | null
  bid_limit_jpy: number; open_limit_jpy: number | null; fee_rule_id: string | null; history_until: string | null
  suspended_reason: string | null; last_order_at: string | null; app_version?: 'aim' | 'partner'; tier?: 'free' | 'member' | 'partner'
}

/** What a plan can open. The ticks are data an admin sets (AIM > Membership > Plan settings); the database enforces them. */
export type Feature = 'feature_search' | 'price_history' | 'margin_tools' | 'buy_list' | 'priority_requests'
export interface Plan { id: 'free' | 'member' | 'partner'; sort: number; name: string; price_month: number; price_year: number; features: string[]; sourcing_limit: number | null; recommended: boolean }
// before database update 74 there is no plans table: the same rules as the database had then
const BUILT_IN: Plan[] = [
  { id: 'free', sort: 0, name: 'Free', price_month: 0, price_year: 0, features: [], sourcing_limit: 2, recommended: false },
  { id: 'member', sort: 1, name: 'Member', price_month: 0, price_year: 0, features: ['feature_search', 'price_history', 'margin_tools'], sourcing_limit: null, recommended: false },
  { id: 'partner', sort: 2, name: 'Partner', price_month: 0, price_year: 0, features: ['feature_search', 'price_history', 'margin_tools', 'buy_list', 'priority_requests'], sourcing_limit: null, recommended: false },
]

export function useAuth() {
  const db = useDb()
  const user = useState<any>('auth-user', () => null)
  const profile = useState<Profile | null>('auth-profile', () => null)
  const ready = useState('auth-ready', () => false)
  const device = useDeviceLock()
  const fees = useFeeTable()
  const access = useState<any>('aim-access', () => null)
  const savedPlans = useState<Plan[] | null>('auth-plans', () => null)
  const plans = computed(() => savedPlans.value || BUILT_IN)

  const isStaff = computed(() => ['admin', 'staff', 'manager', 'accounts'].includes(profile.value?.role as string))
  const isAdmin = computed(() => profile.value?.role === 'admin')
  /** Japan staff: the Japan screens in the hub and the margin, nothing else (the database enforces it). */
  const isJapan = computed(() => profile.value?.role === 'japan')
  const RANK: Record<string, number> = { free: 0, member: 1, partner: 2 }
  /** The plan that counts today: a plan with an end date in the past is Free (the database applies the same rule). */
  const planNow = computed<'free' | 'member' | 'partner'>(() => {
    const end = profile.value?.expires_at
    if (profile.value?.role === 'ap_holder' && end && new Date(end).getTime() <= Date.now()) return 'free'
    if (['marketing', 'distributor'].includes(profile.value?.role as string)) return 'partner'      // they show a customer everything a dealer can see
    return profile.value?.tier || 'member'
  })
  /** Staff pass every tier; an AP holder needs a tier at least `min` (a missing tier counts as member: the default). */
  const hasTier = (min: 'free' | 'member' | 'partner') => isStaff.value || (RANK[planNow.value] ?? 1) >= RANK[min]!
  const planOf = (id: string) => plans.value.find((x) => x.id === id) || BUILT_IN[0]!
  const planLabel = (id: string) => planOf(id).name
  /** Staff have everything; a dealer has what the plan that counts today has ticked. */
  const hasFeature = (key: Feature) => isStaff.value || planOf(planNow.value).features.includes(key)
  async function loadPlans() {
    if (!user.value) return
    const { data, error } = await db.from('plans').select('*').order('sort')
    if (!error && data?.length === 3) savedPlans.value = data as Plan[]
    // the fee table depends on the plan, so it is read again whenever the plans are
    await fees.load().catch(() => {})
  }
  /** Marketing people and distributors: AIM and Lite only (invite link, leads, demo). The database gives them nothing else. */
  const isPartnerRole = computed(() => ['marketing', 'distributor'].includes(profile.value?.role as string))
  const isCustomer = computed(() => profile.value?.role === 'customer')
  /** A walk-in customer whose viewing time is over (the server has already stopped giving them data). */
  const customerExpired = () => profile.value?.role === 'customer' && (!profile.value.expires_at || new Date(profile.value.expires_at).getTime() <= Date.now())
  const hasHistory = computed(() => !!profile.value?.history_until && profile.value.history_until >= new Date().toISOString().slice(0, 10))

  async function loadProfile() {
    if (!user.value) { profile.value = null; return }
    const { data } = await db.from('profiles').select('*').eq('id', user.value.id).maybeSingle()
    profile.value = (data as Profile) || null
  }

  /** A dealer's device must be registered before the database answers anything else (database update 72). */
  async function checkDevice() {
    const p = profile.value
    if (!user.value || !p || p.role !== 'ap_holder') { device.reset(); return }
    // suspended for too many devices: asked again only to get the support contact
    const forDevices = p.status === 'suspended' && /^Too many devices/.test(p.suspended_reason || '')
    if (p.status !== 'active' && !forDevices) { device.reset(); return }
    const first = !device.checkedAt.value
    const result = await device.check()
    if ((result === 'suspended' || result === 'held') && p.status === 'active') await loadProfile()
    // registering the first time can start the free trial (database update 74): read the plan again
    else if (result === 'ok' && first && p.tier === 'free') await loadProfile()
  }

  let listening = false
  async function init() {
    if (ready.value) return
    const { data } = await db.auth.getSession()
    user.value = data.session?.user ?? null
    await loadProfile()
    await checkDevice()
    await loadPlans()
    ready.value = true
    if (!listening) {
      listening = true
      // do not await Supabase calls inside this callback (it can deadlock the auth client)
      db.auth.onAuthStateChange((_e, session) => {
        user.value = session?.user ?? null
        setTimeout(loadProfile, 0)
      })
    }
  }

  async function signIn(email: string, password: string) {
    const { error } = await db.auth.signInWithPassword({ email, password })
    if (error) throw error
    const { data } = await db.auth.getSession()
    user.value = data.session?.user ?? null
    await loadProfile()
    await checkDevice()
    await loadPlans()
  }

  /** The code for moving the account to this device, sent to the account's own email. */
  async function sendDeviceCode() {
    const { error } = await db.auth.signInWithOtp({ email: user.value!.email, options: { shouldCreateUser: false } })
    if (error) throw error
  }
  async function confirmDeviceCode(code: string) {
    const { data, error } = await db.auth.verifyOtp({ email: user.value!.email, token: code, type: 'email' })
    if (error) throw error
    user.value = data.session?.user ?? user.value
    await loadProfile()
    await checkDevice()
    await loadProfile()
    await loadPlans()
  }

  async function signUp(email: string, password: string, meta: Record<string, string>) {
    const { data, error } = await db.auth.signUp({ email, password, options: { data: meta, emailRedirectTo: location.origin } })      // a confirmation e-mail returns to the address they signed up on
    if (error) throw error
    return data
  }

  /** Sends the "choose a new password" e-mail. The answer never says whether the address has an account. */
  async function resetPassword(email: string) {
    const { error } = await db.auth.resetPasswordForEmail(email, { redirectTo: location.origin + '/reset' })
    if (error) throw error
  }

  /** A customer's first visit starts their viewing clock (the server does it once). */
  async function startCustomerAccess() {
    const { error } = await db.rpc('start_customer_access')
    if (error) throw error
    await loadProfile()
  }

  async function signOut() {
    // this device only: the default would also sign out the device that is working now
    if (isPartnerRole.value && user.value) clearDemo(user.value.id)      // practice items do not outlive the sign-in
    await db.auth.signOut({ scope: 'local' })
    device.reset()
    fees.clear()
    access.value = null      // the next person gets their own switches
    user.value = null
    profile.value = null
  }

  return { user, profile, ready, isStaff, isAdmin, isJapan, isPartnerRole, isCustomer, customerExpired, planNow, hasTier, hasFeature, plans, planOf, planLabel, loadPlans, hasHistory, init, loadProfile, signIn, signUp, startCustomerAccess, resetPassword, checkDevice, sendDeviceCode, confirmDeviceCode, signOut }
}
