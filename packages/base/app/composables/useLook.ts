// One outsider app, two looks. A dealer's look and extra screens follow the version on their account (database updates 88, 89);
// before signing in, the Partner look is used for visitors who came from partner.paw-j.com. Staff and walk-in viewers see AIM.
export type Look = 'aim' | 'partner'
export type Tool = 'today' | 'margin' | 'explorer' | 'history' | 'buylist' | 'preferences' | 'requests' | 'alerts'

/** The extra screens that can be switched per version, in the order the menu shows them. */
export const TOOLS: { key: Tool; path: string; label: string; short: string }[] = [
  { key: 'today', path: '/today', label: 'Today for you', short: 'Today' },
  { key: 'margin', path: '/margin', label: 'Margin analysis', short: 'Margin' },
  { key: 'explorer', path: '/explorer', label: 'Market explorer', short: 'Explorer' },
  { key: 'history', path: '/history', label: 'History price', short: 'History' },
  { key: 'buylist', path: '/buylist', label: 'My buy list', short: 'Buy list' },
  { key: 'preferences', path: '/preferences', label: 'My preferences', short: 'Prefs' },
  { key: 'requests', path: '/requests', label: 'Find me a car', short: 'Request' },
  { key: 'alerts', path: '/alerts', label: 'Alerts', short: 'Alerts' },
]

/** Did this visitor come through the Partner address? Remembered for this tab only: going straight to the app shows AIM. */
function arrivedAs(): Look {
  if (!import.meta.client) return 'aim'
  let kept: string | null = null
  try { kept = sessionStorage.getItem('look') } catch { /* private mode */ }
  const asked = new URLSearchParams(location.search).get('v')
  const from = asked === 'partner' || asked === 'aim' ? asked : /^partner\./.test(location.hostname) || /\/\/partner\.paw-j\.com/.test(document.referrer) ? 'partner' : null
  const look = (from || kept) === 'partner' ? 'partner' : 'aim'
  try { sessionStorage.setItem('look', look) } catch { /* private mode */ }
  return look
}

export function useLook() {
  const cfg = useRuntimeConfig().public
  const { profile } = useAuth()
  const arrived = useState<Look>('look-arrived', arrivedAs)
  const look = computed<Look>(() => {
    if (cfg.hub === true) return 'aim'
    if (cfg.appKind === 'lite') return 'partner'
    const p = profile.value
    if (p) return p.role === 'ap_holder' && p.app_version === 'partner' ? 'partner' : 'aim'
    return arrived.value
  })
  const isPartner = computed(() => look.value === 'partner')

  // which extra screens this dealer's version has. null = all of them (staff, walk-in viewers, and AIM before database update 89)
  const tools = useState<string[] | null>('look-tools', () => null)
  const toolsFor = useState('look-tools-for', () => '')
  async function loadTools(force = false) {
    const p = profile.value
    const key = p?.role === 'ap_holder' ? `${p.id}:${p.app_version || 'aim'}` : ''
    if (!force && toolsFor.value === key) return
    if (!key) { tools.value = null; toolsFor.value = ''; return }
    const { data, error } = await useDb().from('version_settings').select('tools').eq('version', p!.app_version || 'aim').maybeSingle()
    // before update 89 there is no list: AIM keeps every screen, Partner has none of the extra ones
    tools.value = !error && Array.isArray((data as any)?.tools) ? (data as any).tools : p!.app_version === 'partner' ? [] : null
    toolsFor.value = key
  }
  const toolOn = (t: Tool) => tools.value === null || tools.value.includes(t)
  /** The saved import fees of this look: AIM and Partner keep their own shared defaults. */
  const feesRpc = () => (isPartner.value ? 'import_fees_lite' : 'import_fees')

  return { look, isPartner, tools, loadTools, toolOn, feesRpc }
}
