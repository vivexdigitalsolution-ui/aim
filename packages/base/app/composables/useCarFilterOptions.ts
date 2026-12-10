/**
 * The make and model lists of a cars page, read from the cars that are open now, for the chosen type of sale. The models are read only
 * once a make is chosen. A bidding car's model list is its `model_family` ("ALPHARD": its `model` also holds the trim, "ALPHARD Z");
 * a One price car's `model` is the model itself. Filter on the same column: modelColumn().
 *
 * The database sends back only the different values (database file 120: car_filter_options), a few dozen rows. Before that file is run
 * the page falls back to reading every open car and taking away the repeats, as it did before (slow, but it works).
 * An answer is kept for 10 minutes, so coming back to the page or choosing the same make again asks nothing.
 */
export function useCarFilterOptions() {
  const db = useDb()
  const brands = ref<string[]>([]), models = ref<string[]>([])
  const modelsLoading = ref(false)
  const modelColumn = (kind: string) => (kind === 'one_price' ? 'model' : 'model_family')
  const cache = useState<Record<string, { at: number; list: string[] }>>('car-filter-options', () => ({}))
  const useRpc = useState<boolean>('car-filter-rpc', () => true)      // false once we have seen the database does not have file 120 yet
  const TTL = 10 * 60_000
  const sorted = (a: string[]) => [...new Set(a.filter(Boolean))].sort((x, y) => x.localeCompare(y, 'en', { numeric: true }))

  /** every value of one column among the open cars, read page by page (the old way: the database answers 1,000 rows at most) */
  async function valuesSlow(kind: string, column: string, brand?: string): Promise<string[]> {
    const nowIso = new Date().toISOString()
    const page = async (from: number, count?: 'exact') => {
      let q: any = kind === 'one_price'
        ? openOffers(db.from('one_price_lots').select(column, count ? { count } : undefined))
        : db.from('lots').select(column, count ? { count } : undefined).gt('bid_deadline', nowIso).eq('my_eligible', true)
      if (brand) q = q.eq('brand', brand)
      const r = await q.order('id').range(from, from + 999)
      if (r.error) throw r.error
      return r
    }
    const first = await page(0, 'exact')
    const rest = await Promise.all(Array.from({ length: Math.max(0, Math.ceil((first.count || 0) / 1000) - 1) }, (_, i) => page((i + 1) * 1000)))
    return sorted([first, ...rest].flatMap((r) => (r.data || []).map((x: any) => String(x[column] || '').trim())))
  }

  async function values(kind: string, column: string, brand?: string): Promise<string[]> {
    const key = `${kind}|${column}|${brand || ''}`
    const hit = cache.value[key]
    if (hit && Date.now() - hit.at < TTL) return hit.list
    let list: string[] | null = null
    if (useRpc.value) {
      const r = await db.rpc('car_filter_options', { p_kind: kind, p_field: column === 'brand' ? 'brand' : 'model', p_brand: brand || null })
      if (!r.error) list = sorted((r.data || []).map((x: any) => String(x).trim()))
      else useRpc.value = false      // the function is not in the database yet (file 120): use the old way
    }
    if (!list) list = await valuesSlow(kind, column, brand)
    cache.value[key] = { at: Date.now(), list }
    return list
  }

  // a slower, older answer must not replace a newer one (the type of sale or the make was changed meanwhile)
  let brandAsk = 0, modelAsk = 0
  async function loadBrands(kind: string) {
    const mine = ++brandAsk
    const list = await values(kind, 'brand')
    if (mine === brandAsk) brands.value = list
  }
  async function loadModels(kind: string, brand: string) {
    const mine = ++modelAsk
    models.value = []
    if (!brand) { modelsLoading.value = false; return }
    modelsLoading.value = true
    try {
      const list = await values(kind, modelColumn(kind), brand)
      if (mine === modelAsk) models.value = list
    } finally { if (mine === modelAsk) modelsLoading.value = false }
  }

  return { brands, models, modelsLoading, modelColumn, loadBrands, loadModels }
}
