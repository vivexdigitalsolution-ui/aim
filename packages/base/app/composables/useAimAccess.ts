// Which AIM screens are switched off for the signed-in person (hub > Access control > AIM). Staff never have any.
// Before database update 157 there is no list: everything stays open.
export function useAimAccess() {
  const db = useDb()
  const state = useState<{ at: number; closed: string[] } | null>('aim-access', () => null)
  async function load(force = false) {
    if (!force && state.value && Date.now() - state.value.at < 30_000) return
    const r = await db.rpc('aim_my_closed')
    state.value = { at: Date.now(), closed: !r.error && Array.isArray(r.data) ? r.data : [] }
  }
  const closed = computed(() => state.value?.closed || [])
  const isOpen = (key: string) => !closed.value.includes(key)
  /** Addresses that belong to no switchable screen (dashboard, account and so on) are always open. */
  const openPath = (path: string) => {
    const p = path.split('?')[0]!
    const screen = AIM_SCREENS.find((x) => x.paths.some((a) => p === a || p.startsWith(a + '/')))
    return !screen || isOpen(screen.key)
  }
  const reset = () => { state.value = null }
  return { load, closed, isOpen, openPath, reset }
}
