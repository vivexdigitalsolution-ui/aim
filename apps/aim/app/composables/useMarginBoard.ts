import { mergeManualRows, DEFAULT_PORT_MYR, DEFAULT_INLAND_MYR, DEFAULT_AP_FEE_MYR, historyPrice, lookupMarketById, sellFromRow, maxBidJpy, marginAtBid, type IdMarketRow, type Confidence } from '@aim/core'

export interface BoardLot {
  id: string; brand: string; model: string; model_code: string | null; grade: string | null; mfg_year: number | null; mileage_km: number | null; color?: string | null
  start_price_jpy: number | null; photos: string[] | null; venue: string; auction_date: string; lot_no: string; bid_deadline: string
  variant_id: string | null; model_id: string | null; level: 'variant' | 'model' | 'none'
  dutyMyr: number | null            // staff: the duty. AP holder: duty + port + inland as ONE number
  costParts?: { dutyMyr: number; portMyr: number; inlandMyr: number } | null      // AP holder: the same number split in its three parts (migration 53); null before it is run
  market: { row: IdMarketRow; wider: boolean } | null
  history: { price: number; n: number; basis: string; few: boolean } | null
}
// japanInlandJpy: the extra Japan inland transfer (yen) when the car is far from the port; port / inland (RM) default to the company's fees. reconMyr (a plain RM amount) is still accepted by older pages.
export interface Settings { targetPct: number; reconMyr?: number; japanInlandJpy?: number; portMyr?: number; inlandMyr?: number; apFeeMyr: number }
export interface Evaluated extends BoardLot {
  sellMyr: number | null; confidence: Confidence; maxBid: number | null
  headroom: number | null            // max bid minus the usual winning price: positive = room to move
  atHistory: { profitMyr: number; marginPct: number; landedMyr: number } | null
}

/**
 * Everything the margin screens need, loaded once: open lots, their catalog link, duty, the Malaysian market row (by catalog ids) and the usual winning price
 * (history price of the same model and grade). Staff only today: duty (lot_costs) is staff-only data.
 */
export function useMarginBoard() {
  const db = useDb()
  const { isStaff } = useAuth()
  const { load: loadRef } = useReference()
  const fees = useState('margin-fees', () => ({ portMyr: DEFAULT_PORT_MYR, inlandMyr: DEFAULT_INLAND_MYR, apFeeMyr: DEFAULT_AP_FEE_MYR }))
  const lots = useState<BoardLot[]>('margin-lots', () => [])
  const rate = useState<number>('margin-rate', () => 0)
  const marketAsOf = useState<string | null>('margin-asof', () => null)
  const marketRows = useState<IdMarketRow[]>('margin-market', () => [])
  const stats = useState('margin-stats', () => ({ open: 0, noLink: 0, noMarket: 0, noDuty: 0 }))
  const loaded = useState('margin-loaded', () => false)

  const chunks = <T,>(a: T[], n: number) => { const o: T[][] = []; for (let i = 0; i < a.length; i += n) o.push(a.slice(i, i + n)); return o }

  /** a few requests at a time: much quicker than one after another, without flooding the database */
  async function inTurns<T>(list: T[], fn: (x: T) => Promise<void>, at = 4) { for (let i = 0; i < list.length; i += at) await Promise.all(list.slice(i, i + at).map(fn)) }

  /** Sets `history` (the usual winning price) on the given lots: one batch of queries for just those lots. */
  async function loadHistory(need: any[]) {
    const saleKey = (brand: string, model: string) => brand + '|' + model.trim().toUpperCase()
    const sold = new Map<string, any[]>()
    for (const brand of new Set(need.map((l) => l.brand))) {
      const mine = need.filter((l) => l.brand === brand), years = mine.map((l) => l.mfg_year!)
      for (const names of chunks([...new Set(mine.map((l) => l.model))], 25)) {
        for (let from = 0; ; from += 1000) {
          const { data, error } = await db.from('lot_history').select('model,grade,sold_price_jpy,mfg_year,model_code,mileage_km,color,auction_date').eq('brand', brand).in('model', names)
            .eq('result', 'sold').gt('sold_price_jpy', 0).gte('mfg_year', Math.min(...years) - 1).lte('mfg_year', Math.max(...years) + 1).order('id').range(from, from + 999)
          if (error) break      // a plan without the sold results: no usual price
          for (const s of (data || []) as any[]) { const k = saleKey(brand, s.model); (sold.get(k) || sold.set(k, []).get(k)!).push({ ...s, price: Number(s.sold_price_jpy) }) }
          if ((data || []).length < 1000) break
        }
      }
    }
    for (const l of need) l.history = historyPrice(sold.get(saleKey(l.brand, l.model)) || [], l)
  }

  /** Only the exchange rate and the fees: quick. Pages that need no list of all open cars (the Recommend list) use this and skip load(). */
  async function loadFees() {
    if (isStaff.value) {
      const ref = await loadRef()
      rate.value = ref.fx['JPY']?.rate || 0
      // the Offer report's own settings, so staff see the same numbers as the report
      const pre = useLook().isPartner.value ? 'lite' : 'offer'      // the Partner version keeps its own shared fee defaults
      const pr = await db.from('calc_presets').select('preset_key,amount').in('preset_key', [pre + '_port_myr', pre + '_inland_myr', pre + '_ap_fee_myr'])
      const g = (k: string) => Number((pr.data || []).find((r: any) => r.preset_key === k)?.amount)
      fees.value = { portMyr: g(pre + '_port_myr') >= 0 ? g(pre + '_port_myr') : pre === 'lite' ? 0 : DEFAULT_PORT_MYR, inlandMyr: g(pre + '_inland_myr') >= 0 ? g(pre + '_inland_myr') : pre === 'lite' ? 0 : DEFAULT_INLAND_MYR, apFeeMyr: g(pre + '_ap_fee_myr') >= 0 ? g(pre + '_ap_fee_myr') : pre === 'lite' ? 0 : DEFAULT_AP_FEE_MYR }
    } else {
      const r = await db.rpc('ap_jpy_rate')
      if (r.error) throw r.error
      rate.value = Number(r.data) || 0
      fees.value = { portMyr: 0, inlandMyr: 0, apFeeMyr: DEFAULT_AP_FEE_MYR }   // port + inland are inside the one cost number the server gives an AP
    }
  }

  /** The Malaysian market rows: the newest snapshot, with the hand-entered prices on top */
  async function loadMarket(): Promise<IdMarketRow[]> {
    const latest = await db.from('market_stats').select('as_of').eq('source', 'carznexus').order('as_of', { ascending: false }).limit(1)
    marketAsOf.value = latest.data?.[0]?.as_of || null
    const fetchRows = async (q: () => any) => {
      const out: any[] = []
      for (let from = 0; ; from += 1000) {
        const { data, error } = await q().order('level').order('ref_id').order('year_from').order('year_to').range(from, from + 999)
        if (error) throw error
        out.push(...(data || []))
        if ((data || []).length < 1000) break
      }
      return out
    }
    const num = (r: any): IdMarketRow => ({ ...r, min_myr: Number(r.min_myr), p25_myr: Number(r.p25_myr), median_myr: Number(r.median_myr), p75_myr: Number(r.p75_myr), max_myr: Number(r.max_myr) })
    const snap = marketAsOf.value ? (await fetchRows(() => db.from('market_stats').select('*').eq('source', 'carznexus').eq('as_of', marketAsOf.value!))).map(num) : []
    const manual = (await fetchRows(() => db.from('market_stats').select('*').eq('source', 'manual').order('as_of', { ascending: false }))).map(num)
    marketRows.value = mergeManualRows(snap, manual)
    return marketRows.value
  }

  /** Turns lots (as read from the lots table) into board lots: catalog link, duty, market row, usual winning price. */
  async function buildLots(open: any[], fresh = true): Promise<BoardLot[]> {
    const ids = open.map((l) => l.id)
    const cat = new Map<string, any>(), cost = new Map<string, number>(), parts = new Map<string, { dutyMyr: number; portMyr: number; inlandMyr: number }>()
    await inTurns(chunks(ids, 100), async (part) => {
      const [c, k] = await Promise.all([
        db.from('lot_catalog').select('lot_id,variant_id,model_id,level').in('lot_id', part),
        isStaff.value ? db.from('lot_costs').select('lot_id,duty_myr').in('lot_id', part) : db.rpc('ap_lot_costs', { p_lot_ids: part }),
      ])
      if (c.error) throw c.error
      if (k.error) throw k.error
      for (const r of c.data || []) cat.set(r.lot_id, r)
      for (const r of (k.data || []) as any[]) {
        const v = isStaff.value ? r.duty_myr : r.fixed_myr; if (v != null) cost.set(r.lot_id, Number(v))
        if (!isStaff.value && r.duty_myr != null && r.port_myr != null && r.inland_myr != null) parts.set(r.lot_id, { dutyMyr: Number(r.duty_myr), portMyr: Number(r.port_myr), inlandMyr: Number(r.inland_myr) })
      }
    })

    // an AP holder now gets the three parts (migration 53): the board then works like the staff one, with the duty alone and the port / inland fees the AP can change
    if (!isStaff.value && parts.size) {
      const first = parts.values().next().value!
      fees.value = { portMyr: first.portMyr, inlandMyr: first.inlandMyr, apFeeMyr: fees.value.apFeeMyr }
      if (useLook().isPartner.value) { const e = (await db.rpc('import_fees_lite')).data?.effective; if (e) fees.value = { portMyr: Number(e.port_myr) || 0, inlandMyr: Number(e.inland_myr) || 0, apFeeMyr: Number(e.ap_fee_myr) || 0 } }
      for (const [id, pt] of parts) cost.set(id, pt.dutyMyr)
    }

    // market rows: the newest CarzNexus snapshot, plus every hand-entered (manual) price; a manual price overrides the snapshot for the same car and year
    const mk = fresh || !marketRows.value.length ? await loadMarket() : marketRows.value

    const out: BoardLot[] = open.map((l) => {
      const c = cat.get(l.id)
      const link = c ? { variantId: c.variant_id as string | null, modelId: c.model_id as string | null } : { variantId: null, modelId: null }
      return {
        ...l, variant_id: link.variantId, model_id: link.modelId, level: c?.level || 'none',
        dutyMyr: cost.get(l.id) ?? null, costParts: parts.get(l.id) ?? null, market: lookupMarketById(mk, { ...link, year: l.mfg_year }), history: null,
      }
    })

    // the usual winning price, like for like (core historyPrice): the past sales of the same make and the very same model name (the trim is
    // part of it), from the year before to the year after. historyPrice then narrows them by chassis code, score, year, mileage and colour.
    await loadHistory(out.filter((l) => l.market && l.dutyMyr != null && l.mfg_year))
    return out
  }

  async function load(force = false) {
    if (loaded.value && !force) return
    await loadFees()

    const open: any[] = []
    for (let from = 0; ; from += 1000) {
      const { data, error } = await db.from('lots').select('id,brand,model,model_code,grade,color,mfg_year,mileage_km,start_price_jpy,photos,venue,auction_date,lot_no,bid_deadline')
        .gt('bid_deadline', new Date().toISOString()).eq('my_eligible', true).order('bid_deadline').order('id').range(from, from + 999)
      if (error) throw error
      open.push(...(data || []))
      if ((data || []).length < 1000) break
    }
    const out = await buildLots(open)

    lots.value = out
    stats.value = { open: out.length, noLink: out.filter((l) => l.level === 'none').length, noMarket: out.filter((l) => !l.market).length, noDuty: out.filter((l) => l.dutyMyr == null).length }
    loaded.value = true
  }

  /**
   * For the dashboards' "Best room to bid": only a car of a type with a Malaysian price can be ranked, so only those are read
   * (not all the open cars). The soonest closing `max` of them.
   */
  async function loadBest(max = 600): Promise<BoardLot[]> {
    if (loaded.value) return lots.value
    const [, market] = await Promise.all([loadFees(), loadMarket()])
    const ids = new Set<string>()
    for (const [col, level] of [['variant_id', 'variant'], ['model_id', 'model']] as const) {
      const refs = [...new Set(market.filter((r: any) => r.level === level).map((r: any) => r.ref_id))]
      await inTurns(chunks(refs, 100), async (part) => {
        for (let from = 0; ; from += 1000) {
          const { data, error } = await db.from('lot_catalog').select('lot_id').in(col, part).order('lot_id').range(from, from + 999)
          if (error) throw error
          for (const r of (data || []) as any[]) ids.add(r.lot_id)
          if ((data || []).length < 1000) break
        }
      })
    }
    const open: any[] = [], nowIso = new Date().toISOString()
    await inTurns(chunks([...ids], 100), async (part) => {
      const { data, error } = await db.from('lots').select('id,brand,model,model_code,grade,color,mfg_year,mileage_km,start_price_jpy,photos,venue,auction_date,lot_no,bid_deadline').in('id', part).gt('bid_deadline', nowIso).eq('my_eligible', true)
      if (error) throw error
      open.push(...(data || []))
    })
    if (!open.length) return []
    return buildLots(open.sort((a, b) => String(a.bid_deadline).localeCompare(String(b.bid_deadline))).slice(0, max), false)
  }

  /** Just the given cars (the ones on screen): the same numbers as load(), without reading all 10,000+ open cars. Adds them to lots; does not mark the board as fully loaded. */
  async function loadFor(rows: any[]) {
    const have = new Set(lots.value.map((l) => l.id))
    const ids = [...new Set(rows.filter((r) => !r.op && !have.has(r.id)).map((r) => r.id as string))]
    if (!ids.length) return
    if (!(rate.value > 0)) await loadFees()
    const got: any[] = []
    for (const part of chunks(ids, 100)) {
      const { data, error } = await db.from('lots').select('id,brand,model,model_code,grade,color,mfg_year,mileage_km,start_price_jpy,photos,venue,auction_date,lot_no,bid_deadline').in('id', part)
      if (error) throw error
      got.push(...(data || []))
    }
    const out = await buildLots(got, false)
    const seen = new Set(lots.value.map((l) => l.id))
    lots.value = [...lots.value, ...out.filter((l) => !seen.has(l.id))]
  }

  /** The numbers for one lot under the chosen target margin and recon cost. Pure: no database. */
  function evaluate(l: BoardLot, s: Settings): Evaluated {
    const none: Evaluated = { ...l, sellMyr: null, confidence: 'none', maxBid: null, headroom: null, atHistory: null }
    if (!l.market || l.dutyMyr == null || !(rate.value > 0)) return none
    const { sellMyr, confidence } = sellFromRow(l.market.row, l.market.wider)
    if (!sellMyr) return { ...none, confidence }
    const costs = { rate: rate.value, dutyMyr: l.dutyMyr, reconMyr: s.reconMyr ?? Math.round((s.japanInlandJpy || 0) * rate.value), portMyr: s.portMyr ?? fees.value.portMyr, inlandMyr: s.inlandMyr ?? fees.value.inlandMyr, apFeeMyr: s.apFeeMyr }
    const maxBid = maxBidJpy({ sellMyr, targetPct: s.targetPct, ...costs })
    const at = l.history ? marginAtBid({ bodyJpy: l.history.price, sellMyr, ...costs }) : null
    return { ...l, sellMyr, confidence, maxBid, headroom: l.history ? maxBid - l.history.price : null, atHistory: at ? { profitMyr: at.profitMyr, marginPct: at.marginPct, landedMyr: at.landedMyr } : null }
  }

  return { lots, rate, fees, marketAsOf, marketRows, stats, loaded, load, loadBest, loadFor, loadFees, loadHistory, evaluate }
}
