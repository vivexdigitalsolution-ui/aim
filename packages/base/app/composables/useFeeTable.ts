import { setFeeTable, type AgentTier } from '@aim/core'

/** The CIF / agent fee table that every price on screen uses for the person signed in (database update 87). */
export function useFeeTable() {
  const db = useDb()
  const own = useState('fee-table-own', () => false)
  const confirmed = useState<number | null>('fee-table-confirmed', () => null)      // the CIF staff confirmed for this dealer (database update 95)
  const rowsToTiers = (rows: any[]): AgentTier[] => rows.map((r) => ({ upTo: r.to_jpy == null ? null : Number(r.to_jpy), fee: Number(r.value), pct: r.mode === 'percent' }))

  function clear() { own.value = false; confirmed.value = null; setFeeTable(null) }

  async function load() {
    const { data, error } = await db.rpc('my_fee_table')
    if (!error) {
      if (!data) return clear()
      const d = data as { own: boolean; tiers: AgentTier[]; extra: number; confirmed?: number | null }
      own.value = !!d.own; confirmed.value = d.own || d.confirmed == null ? null : Number(d.confirmed)
      // a dealer's own table is their whole figure: nothing of ours is added to it
      setFeeTable({ tiers: d.tiers || [], extraJpy: Number(d.extra) || 0, confirmedJpy: confirmed.value, onePriceJpy: d.own ? 0 : await onePriceExtra() })
      return
    }
    // before update 87: the dealer's own table, else the CIF rates table (without the Free extra)
    confirmed.value = null
    const mine = (await db.rpc('my_agent_tiers')).data as AgentTier[] | null
    if (mine?.length) { own.value = true; setFeeTable({ tiers: mine, extraJpy: 0 }); return }
    const team = (await db.from('cif_rates').select('to_jpy,mode,value').eq('active', true).order('from_jpy')).data
    if (!team?.length) return clear()
    own.value = false
    setFeeTable({ tiers: rowsToTiers(team), extraJpy: 0, onePriceJpy: await onePriceExtra() })
  }

  /** The extra for a One Price car, as set on the CIF rates page. */
  async function onePriceExtra() {
    const { data } = await db.from('cif_settings').select('one_price_extra_jpy').maybeSingle()
    return Number((data as any)?.one_price_extra_jpy) || 0
  }

  return { own, confirmed, load, clear }
}
