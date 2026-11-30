/**
 * The make and model lists of a cars page, read from the cars that are open now, for the chosen type of sale. The models are read only
 * once a make is chosen. A bidding car's model list is its `model_family` ("ALPHARD": its `model` also holds the trim, "ALPHARD Z");
 * a One price car's `model` is the model itself. Filter on the same column: modelColumn().
 */
export function useCarFilterOptions() {
  const db = useDb()
  const brands = ref<string[]>([]), models = ref<string[]>([])
  const modelsLoading = ref(false)
  const modelColumn = (kind: string) => (kind === 'one_price' ? 'model' : 'model_family')

  /** every value of one column among the open cars. The database answers 1,000 rows at most, so it is read page by page. */
  async function values(kind: string, column: string, brand?: string): Promise<string[]> {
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
    // the other pages are asked for together
    const rest = await Promise.all(Array.from({ length: Math.max(0, Math.ceil((first.count || 0) / 1000) - 1) }, (_, i) => page((i + 1) * 1000)))
    const all = [first, ...rest].flatMap((r) => (r.data || []).map((x: any) => String(x[column] || '').trim()))
    return [...new Set(all.filter(Boolean))].sort((a, b) => a.localeCompare(b, 'en', { numeric: true }))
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
