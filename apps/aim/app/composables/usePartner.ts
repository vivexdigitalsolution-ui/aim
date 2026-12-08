// Marketing people and distributors: one read of their own figures (database update 103, partner_me). Nothing else about dealers is readable by them.
export function usePartner() {
  const db = useDb()
  const d = useState<any>('partner-me', () => null)
  const err = useState('partner-err', () => '')
  const loading = useState('partner-loading', () => false)
  async function load(force = false) {
    if (d.value && !force) return
    loading.value = true; err.value = ''
    const { data, error } = await db.rpc('partner_me')
    loading.value = false
    if (error) { err.value = commMissing(error) ? 'This is not switched on yet. Ask the company to finish the database update.' : error.message; return }
    d.value = data
  }
  const lines = computed<any[]>(() => (d.value?.earnings?.lines || []).filter((l: any) => l.kind === 'referral'))
  const sum = (states: string[]) => lines.value.filter((l) => states.includes(l.state)).reduce((t, l) => t + Number(l.amount), 0)
  /** The links a dealer or a walk-in buyer can use: AIM sign-up, Lite sign-up, and the walk-in page. */
  const links = computed(() => {
    const code = d.value?.code
    if (!code || !import.meta.client) return null
    return { aim: `${outsiderUrl()}/register?ref=${code}`, lite: `${outsiderUrl('partner')}/register?ref=${code}&v=partner`, walkin: `${outsiderUrl()}/r/${code}` }
  })
  return { d, err, loading, load, lines, sum, links }
}
