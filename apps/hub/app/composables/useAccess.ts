// Which screens the signed-in staff person may open. The admin switches them on and off in Access control; the database enforces the same list.
// Before database file 102 there is no list: everything stays open, as it was.
export function useAccess() {
  const db = useDb()
  const { isAdmin, profile } = useAuth()
  const state = useState<{ at: number; all: boolean; screens: string[] } | null>('hub-access', () => null)

  async function load(force = false) {
    if (!force && state.value && Date.now() - state.value.at < 30_000) return
    const r = await db.rpc('my_access')
    if (r.error || !r.data) {
      // no list in the database yet (before file 102): staff keep everything, Japan staff keep the Japan screens, as before
      const jp = profile.value?.role === 'japan'
      state.value = { at: Date.now(), all: !jp, screens: jp ? SCREENS.filter((x) => (x.to.startsWith('/japan') || x.to === '/car-progress') && !x.adminOnly).map((x) => x.key) : [] }
      return
    }
    state.value = { at: Date.now(), all: !!r.data.all, screens: r.data.screens || [] }
  }
  const can = (key: string) => {
    if (isAdmin.value) return true
    const s = SCREENS.find((x) => x.key === key)
    if (s?.adminOnly) return false
    return !!state.value && (state.value.all || state.value.screens.includes(key))
  }
  const canPath = (path: string) => {
    if (isAdmin.value || ALWAYS.some((p) => path === p || path.startsWith(p + '/'))) return true
    const s = screenOf(path)
    return s ? can(s.key) : true
  }
  /** The first screen this person may open (their landing page). */
  const first = () => SCREENS.find((s) => !s.adminOnly && s.to !== '/security' && can(s.key))?.to || null
  const reset = () => { state.value = null }
  return { load, can, canPath, first, reset, state }
}
