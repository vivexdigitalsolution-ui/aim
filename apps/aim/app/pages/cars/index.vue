
<template>
  <div>
    <h1>Cars at auction</h1>
    <p class="sub hidem">Every open car that passes the age rule, with the starting price in RM at today's rate.<template v-if="toolOn('margin')"> {{ hasFeature('margin_tools') ? 'Open a car for its margin.' : 'Upgrade to see the margin on each car.' }}</template></p>

    <div v-if="!isCustomer && !isHub && toolOn('preferences')" class="prefs">
      <span class="muted small">My preferences</span>
      <button v-for="p in prefs" :key="p.id" class="chip tag" :class="{ on: activePref?.id === p.id }" @click="togglePref(p)">{{ p.name }}</button>
      <button v-if="activePref" class="chip tag" @click="togglePref(activePref)">Clear</button>
      <NuxtLink to="/preferences" class="small ac">{{ prefs.length ? 'Manage' : '+ Save what you look for' }}</NuxtLink>
    </div>

    <div class="card filters">
      <div class="sbox"><input v-model="q" placeholder="Search make or model" @keyup.enter="reload" /><button v-if="q" class="clr" type="button" aria-label="Clear the search" title="Clear" @click="clearQ"><svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" /></svg></button></div>
      <select v-model="kind" aria-label="Type of sale" @change="kindChanged"><option value="bidding">Bidding</option><option value="one_price">One price</option></select>
      <select v-model="platform" aria-label="Platform" title="Which auction platform the car comes from" @change="reload"><option value="">All platforms</option><option v-for="p in PLATFORMS" :key="p.key" :value="p.key">{{ p.label }}</option></select>
      <select v-model="brand" aria-label="Make" @change="brandChanged"><option value="">All makes</option><option v-for="b in brandOptions" :key="b" :value="b">{{ b }}</option></select>
      <select v-model="model" aria-label="Model" :disabled="!brand" :title="brand ? '' : 'Choose a make first'" @change="reload"><option value="">{{ !brand ? 'Select a make first' : modelsLoading ? 'Loading models ...' : 'All models' }}</option><option v-for="m in modelOptions" :key="m" :value="m">{{ m }}</option></select>
      <select v-model.number="yearFrom" aria-label="Year from" @change="reload"><option :value="0">Year from</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
      <select v-model.number="yearTo" aria-label="Year to" @change="reload"><option :value="0">Year to</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
      <NumInput v-model="maxRm" placeholder="Max price RM" style="width: 150px" @keyup.enter="reload" />
      <select v-model="sort" @change="reload">
        <option value="closing">Closing soonest</option><option value="price_asc">Price: low to high</option><option value="price_desc">Price: high to low</option>
        <option value="year_desc">Newest year</option><option value="km_asc">Lowest mileage</option>
      </select>
      <div class="cur" role="group" aria-label="Viewed cars"><button :class="{ on: !hide }" @click="setHide(0)">All</button><button :class="{ on: !!hide }" @click="setHide(1)">Hide viewed</button></div>
      <div class="cur" role="group" aria-label="Currency"><button :class="{ on: cur === 'RM' }" @click="setCur('RM')">RM</button><button :class="{ on: cur === 'JPY' }" @click="setCur('JPY')">¥</button></div>
      <button v-if="kind === 'bidding'" class="btn ghost featbtn" :class="{ on: nFeat || ftext }" :title="hasFeature('feature_search') ? 'Find cars by what is on them: sunroof, leather, TRD ...' : 'Find by feature is part of a paid plan'" @click="hasFeature('feature_search') ? openFeat() : navigateTo('/upgrade')">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6h16M7 12h10M10 18h4" /></svg>Features<span v-if="nFeat || ftext" class="fcount">{{ nFeat + (ftext ? 1 : 0) }}</span><span v-if="nFeat || ftext" class="fx" role="button" tabindex="0" title="Clear the features" aria-label="Clear the features" @click.stop.prevent="clearFeat" @keyup.enter.stop="clearFeat">✕</span><span v-if="!hasFeature('feature_search')" class="flock" title="Part of a paid plan" aria-label="Paid plan" v-html="NAV_ICONS.lock" />
      </button>
      <button class="btn" @click="reload">Search</button>
    </div>
    <div v-if="rate" class="muted small" style="margin: 8px 2px 0">Rate used: ¥1 = RM {{ rate }}</div>

    <div v-if="err" class="err" style="margin-top: 12px">{{ err }}</div>
    <div class="muted small" style="margin: 12px 2px">{{ loading ? 'Loading ...' : total + ' car' + (total === 1 ? '' : 's') }}<template v-if="kind === 'bidding' && (nFeat || ftext)"> · with {{ [...featKeys.map(nameOf), ftext ? '“' + ftext + '”' : ''].filter(Boolean).join(' + ') }} <button class="lnkbtn" @click="clearFeat">clear</button></template><template v-if="hide && !loading && shown.length < cars.length"> · {{ cars.length - shown.length }} viewed hidden</template></div>

    <div class="grid cars" :class="{ reloading }" :aria-busy="reloading">
      <component :is="isBack(c.id) ? 'div' : LinkTag" v-for="c in shown" :key="c.id" v-bind="isBack(c.id) ? {} : { to: c.op ? `/one-price/${c.id}` : `/cars/${c.id}` }" class="card car" :class="{ seen: viewed.has(c.id), 'turn-out': turn.get(c.id) === 'out', 'turn-in': turn.get(c.id) === 'in' }" @click="!isBack(c.id) && viewed.mark(c.id)">
        <div class="ph"><img v-if="c.photos?.[0]" :src="c.photos[0]" loading="lazy" alt="" /><span v-else>no photo</span>
          <span class="gl loc">{{ c.venue }}</span>
          <span v-if="c.bid_deadline" class="gl tm" :class="glassCls(c.bid_deadline)" :title="closingTimeText(c.bid_deadline)">{{ closes(c.bid_deadline) }}</span>
          <button v-if="isStaff" class="rec" :class="{ on: recs.has(c.id) }" :title="recs.has(c.id) ? 'Remove from the recommend list' : 'Recommend this car'" @click.prevent.stop="recommend(c.id, !!c.op)">{{ recs.has(c.id) ? '✔ Recommended' : '＋ Recommend' }}</button>
          <button v-if="!isHub && watch.on.value" class="star" :class="{ on: watch.has(c.id), low: isStaff }" :title="watch.has(c.id) ? 'Remove from watchlist' : 'Watch this car'" @click.prevent.stop="star(c.id, !!c.op)"><StarIcon :filled="watch.has(c.id)" /></button>
          <span v-if="impOf(c)?.kind === 'amt'" class="gl estchip">Est. RM {{ Math.round(impOf(c)!.myr!).toLocaleString('en-US') }}{{ impOf(c)!.few ? ' · few sales' : '' }}</span>
          <div v-if="impOf(c)?.kind === 'amt'" class="estov" aria-hidden="true">
            <span class="el">Est. import price</span>
            <b class="ev">RM {{ Math.round(impOf(c)!.myr!).toLocaleString('en-US') }}</b>
            <span class="es">{{ c.op ? 'at the One price' : impOf(c)!.few ? 'at the suggested bid · few sales' : 'at the suggested bid' }}</span>
          </div></div>
        <div class="body">
          <div class="flrow"><CarFlags accent :docket="c.op ? !!c.docket_id : flags.docket(c.id)" :review="c.op ? !!c.needs_review : flags.review(c.id)" /></div>
          <div class="plabel">{{ c.op ? 'One price' : 'Start price' }}</div>
          <div class="price">{{ c.op && !(c.start_price_jpy > 0) ? 'Not open yet' : money(c.start_price_jpy) }}</div>
          <div v-if="!c.op && marginOf(c.id) != null" class="mg" :class="marginOf(c.id)! >= 0 ? 'up' : 'down'">Margin {{ money(marginOf(c.id)!, 'myr') }}{{ impOf(c)?.few ? ' · few sales' : '' }}</div>
          <div v-else-if="!c.op && (impOf(c)?.kind === 'nocomp' || impOf(c)?.few)" class="mg muted small">{{ impOf(c)!.kind === 'nocomp' ? 'No comparable sales' : 'Few sales' }}</div>
          <div class="name">{{ carTitle(c) }}</div>
          <div class="pills">
            <span v-if="c.mfg_year" class="cpill">{{ c.mfg_month && c.mfg_year ? c.mfg_year + '/' + String(c.mfg_month).padStart(2, '0') : c.mfg_year }}</span>
            <span v-if="c.mileage_km != null" class="cpill">{{ c.mileage_km.toLocaleString('en-US') }} km</span>
            <span v-if="c.grade" class="cpill">Grade {{ c.grade }}</span>
            <button v-if="canImp && dutyRef" type="button" class="flipb" :class="{ on: bk(c.id)?.duty != null }" title="Pick the docket and month to see the import price" aria-label="Open the docket and import price of this car" @click.prevent.stop="openBack(c)">Docket<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9 6 6 6-6 6" /></svg></button>
          </div>
        </div>
        <div v-if="isBack(c.id)" class="back" @click.stop>
          <div class="bhead"><b class="bt">{{ carTitle(c) }}</b><button type="button" class="bx" aria-label="Back to the car" @click="closeBack(c)">✕</button></div>
          <template v-if="bk(c.id)?.lot">
            <button v-if="bk(c.id).lot.sheet_url" type="button" class="bsheet" aria-label="Enlarge the auction sheet" @click="sheetView = bk(c.id).lot.sheet_url"><img :src="bk(c.id).lot.sheet_url" alt="Auction sheet" loading="lazy" /><span>Auction sheet · tap to enlarge</span></button>
            <div v-else class="muted small bnosheet">No auction sheet for this car.</div>
            <label class="bf"><span>Docket</span>
              <select v-model="bk(c.id).docketId" @change="recalc(c)"><option value="">Choose a docket</option><option v-for="d in cands(c)" :key="d.id" :value="d.id">{{ d.model }}{{ d.cc ? ' · ' + d.cc + ' cc' : '' }}</option></select></label>
            <input v-model="bk(c.id).search" class="bsearch" placeholder="Find another docket by name" aria-label="Find another docket" />
            <div class="bf bmon"><span>Registered</span>
              <select v-model.number="bk(c.id).month" aria-label="Registration month" @change="recalc(c)"><option :value="0">Month</option><option v-for="m in 12" :key="m" :value="m">{{ MONTHS[m - 1] }}</option></select>
              <select v-model.number="bk(c.id).year" aria-label="Registration year" @change="recalc(c)"><option :value="0">Year</option><option v-for="y in regYears" :key="y" :value="y">{{ y }}</option></select></div>
            <div class="bres">
              <template v-if="impOf(c)?.kind === 'amt'"><span class="el">Est. import price</span><b>RM {{ Math.round(impOf(c)!.myr!).toLocaleString('en-US') }}</b><span class="es">duty RM {{ Math.round(bk(c.id).duty ?? 0).toLocaleString('en-US') }} · at the suggested bid{{ impOf(c)!.few ? ' · few sales' : '' }}</span></template>
              <span v-else-if="impOf(c)?.kind === 'nocomp'" class="muted small">No comparable sales, so no price can be worked out.</span>
              <span v-else-if="c.op && !(c.price_jpy > 0)" class="muted small">The One price is not open yet, so there is no import price yet.</span>
              <span v-else class="muted small">{{ bk(c.id).docketId ? 'Choose the registration month and year to see the price.' : 'Choose a docket and the registration month to see the import price.' }}</span>
            </div>
            <p v-if="bk(c.id).err" class="err small" style="margin: 0">{{ bk(c.id).err }}</p>
            <button v-if="isStaff && !c.op && bk(c.id).docketId" type="button" class="btn sm bsave" :disabled="bk(c.id).busy" @click="saveBack(c)">{{ bk(c.id).busy ? 'Saving …' : 'Save docket to this car' }}</button>
          </template>
          <div v-else class="muted small" style="padding: 8px 2px">{{ bk(c.id)?.err || 'Loading …' }}</div>
        </div>
      </component>
    </div>
    <Teleport to="body"><div v-if="sheetView" class="sv" role="dialog" aria-label="Auction sheet" @click.self="sheetView = ''"><button type="button" class="svx" aria-label="Close" @click="sheetView = ''">✕</button><div class="svbox" @click.self="sheetView = ''"><img :src="sheetView" alt="Auction sheet" /></div></div></Teleport>
    <div v-if="!loading && !shown.length" class="card muted">{{ cars.length ? 'You have already viewed every car on this page. Press Show more, or switch back to All.' : 'No car matches. Try another make or a higher price.' }}</div>
    <button v-if="cars.length < total" class="btn ghost" style="margin-top: 16px" :disabled="loading" @click="more">Show more ({{ total - cars.length }} left)</button>

    <div v-if="fOpen" class="mbg" @click.self="fOpen = false">
      <div class="modal card" role="dialog" aria-label="Find by feature">
        <div class="mhead"><h2>Find by feature</h2><button class="x" aria-label="Close" @click="fOpen = false">✕</button></div>
        <p class="muted small" style="margin: 0 0 10px">Every auction sheet is read, so you can filter by what is on the car, not only the model. Choose one or more options: a car must have all of them.</p>
        <div class="sbox mbox"><input v-model="dText" placeholder="Search the sheet text: Vellfire, Executive Lounge, TRD ..." aria-label="Search the sheet text" @keyup.enter="applyFeat" /><button v-if="dText" class="clr" type="button" aria-label="Clear the sheet text" title="Clear" @click="clearText"><svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" /></svg></button></div>
        <div class="sbox mbox"><input v-model="dFind" class="optfind" placeholder="Find an option ..." aria-label="Find an option" /><button v-if="dFind" class="clr" type="button" aria-label="Clear" title="Clear" @click="dFind = ''"><svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" /></svg></button></div>
        <div class="mbody">
          <div v-if="fLoad" class="muted">Loading the options ...</div>
          <div v-else-if="fErr" class="err">{{ fErr }}</div>
          <div v-else class="row wrap" style="gap: 6px; justify-content: flex-start">
            <span v-for="f in chips" :key="f.key" class="chip tag" :class="{ on: draft.has(f.key) }" @click="toggleDraft(f.key)">{{ f.label }} <small>{{ f.n }}</small></span>
            <span v-if="!chips.length" class="muted small">No option matches.</span>
          </div>
        </div>
        <div class="mfoot">
          <button class="btn ghost" :disabled="!draft.size && !dText" @click="draft = new Set(); dText = ''">Clear</button>
          <button class="btn" @click="applyFeat">Apply{{ draft.size ? ' (' + draft.size + ')' : '' }}</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { watch as vueWatch } from 'vue'
import { trimmedName, featureLabel, CATALOG, timeLeft, closesInfo, closingTimeText, docketPool, docketBrand, calcDuty, dutyMonth, offerPricing, type Docket, type DutyRate } from '@aim/core'

const db = useDb()
const now = useNow()
const { hasFeature, isStaff, isCustomer } = useAuth()
const { toolOn } = useLook()
const isHub = useRuntimeConfig().public.hub === true      // the staff app has no watchlist or saved preferences
const route = useRoute()
const { rate, loadRate } = useRate()
const watch = useWatch()
const recs = useRecommend()
async function recommend(id: string, op = false) { try { await recs.toggle(id, op) } catch (e: any) { err.value = e.message } }
// saved preferences: one tap applies a set (makes, models, years, price, score)
const prefs = ref<any[]>([]), activePref = ref<any>(null)
const SCORE_ORDER = ['S', '6', '5', '4.5', '4', '3.5', '3', '2', '1', 'R']
async function togglePref(p: any) { activePref.value = activePref.value?.id === p.id ? null : p; await reload() }
async function loadPrefs() {
  if (isCustomer.value) return
  const { data } = await db.from('saved_preferences').select('*').order('created_at')
  prefs.value = data || []
  const want = prefId.value
  if (want) activePref.value = prefs.value.find((p) => p.id === want) || null
}
const board = useMarginBoard()
const cur = ref<'RM' | 'JPY'>('RM')
function setCur(c: 'RM' | 'JPY') { cur.value = c; try { localStorage.setItem('cars-currency', c) } catch { /* private mode */ } }
/** The starting price in the chosen currency; a car with no starting price says so. `myr` = the number is already in RM. */
function money(v: number | null | undefined, unit: 'jpy' | 'myr' = 'jpy') {
  if (v == null || (unit === 'jpy' && !(v > 0))) return 'Price at auction'
  if (cur.value === 'JPY') return '¥' + Math.round(unit === 'jpy' ? v : rate.value > 0 ? v / rate.value : 0).toLocaleString('en-US')
  const myr = unit === 'jpy' ? v * rate.value : v
  return rate.value > 0 || unit === 'myr' ? 'RM ' + Math.round(myr).toLocaleString('en-US') : '—'
}
function clearQ() { q.value = ''; reload() }
async function star(id: string, op = false) { try { await watch.toggle(id, op) } catch (e: any) { err.value = e.message } }
// the margin at the usual winning price (staff and Member plan); the cars page shows only this one number
const marginMap = computed(() => {
  const m = new Map<string, number>()
  if (!board.lots.value.length) return m
  for (const l of board.lots.value) { const e = board.evaluate(l, { targetPct: 12, reconMyr: 3000, apFeeMyr: board.fees.value.apFeeMyr }); if (e.atHistory) m.set(l.id, e.atHistory.profitMyr) }
  return m
})
const marginOf = (id: string) => (toolOn('margin') ? marginMap.value.get(id) ?? null : null)
const q = ref(''), brand = ref(''), model = ref(''), yearFrom = ref(0), yearTo = ref(0), kind = ref('bidding'), platform = ref(''), maxRm = ref<number | null>(null), sort = ref('closing')
const prefId = ref(''), hide = ref(0), feat = ref(''), ftext = ref('')
const viewed = useViewed()
const flags = useCarFlags()
const url = useUrlFilters('cars', { q, brand, model, kind, platform, yearFrom, yearTo, maxRm, sort, pref: prefId, hide, feat, ftext }, { sort: 'closing' })
const cars = ref<any[]>([]), total = ref(0), loading = ref(true), reloading = ref(true), err = ref('')
// the make and model lists come from the open cars of the chosen type of sale
const { brands, models, modelsLoading, modelColumn, loadBrands, loadModels } = useCarFilterOptions()
// the chosen value stays in its list while the list is loading (a filter remembered from before)
const brandOptions = computed(() => (brand.value && !brands.value.includes(brand.value) ? [brand.value, ...brands.value] : brands.value))
const modelOptions = computed(() => (model.value && !models.value.includes(model.value) ? [model.value, ...models.value] : models.value))
const listError = (e: any) => { err.value = 'The make and model lists could not be loaded: ' + e.message }
async function brandChanged() { model.value = ''; quietly(() => loadModels(kind.value, brand.value)).catch(listError); await reload() }
async function kindChanged() {
  // bidding and One price have their own cars: the make stays only if this type has it, the model is chosen again
  model.value = ''
  try { await quietly(() => loadBrands(kind.value)) } catch (e: any) { listError(e) }
  if (brand.value && brands.value.length && !brands.value.includes(brand.value)) brand.value = ''
  quietly(() => loadModels(kind.value, brand.value)).catch(listError)
  await reload()
}
const PAGE = 24
// the platform a car was read from: USS, TAA (the TC-web site: TAA, CAA and the other AA houses) or ASNET. Their cars are told apart by the `source` column.
const PLATFORMS = [{ key: 'uss', label: 'USS' }, { key: 'tcweb', label: 'TAA' }, { key: 'asnet', label: 'ASNET' }]
// ── Est. import price (shows over the photo when the card is hovered) ──
// Duty: the saved duty of the car, or the one docket the car page would pick. Car price: the suggested bid from the sold history (One price car: its fixed price).
// Fees: the same as the car page. Customers (not allowed to see import prices) and cars with no suggested price or no single docket show nothing.
const dutyRef = useState<{ dockets: Docket[]; rates: DutyRate[]; currencies: any[] } | null>('cards-duty-ref', () => null)
const cardFees = useState<{ port: number; inland: number; apFee: number } | null>('cards-fees', () => null)
const cardRows = reactive(new Map<string, any>())
const canImp = ref(true), cardTick = ref(0)
const nn = (v: unknown) => (v === null || v === undefined ? null : Number(v))
async function loadImpRef() {
  if (dutyRef.value && cardFees.value) return
  const [r, f] = await Promise.all([db.rpc('car_duty_reference'), db.rpc('import_fees')])
  if (r.error) throw r.error
  const d = r.data
  dutyRef.value = { dockets: (d.dockets || []).map((x: any) => ({ ...x, amt_12m_24m: nn(x.amt_12m_24m), amt_24m_36m: nn(x.amt_24m_36m), amt_36m_48m: nn(x.amt_36m_48m), amt_48m_60m: nn(x.amt_48m_60m), amt_60m_plus: nn(x.amt_60m_plus) })), rates: (d.rates || []).map((x: any) => ({ ...x, multiplier: Number(x.multiplier) })), currencies: d.currencies || [] }
  const e = f.data?.effective
  cardFees.value = { port: Number(e?.port_myr) || 0, inland: Number(e?.inland_myr) || 0, apFee: Number(e?.ap_fee_myr) || 0 }
}
async function loadCardPrices(list: any[]) {
  if (!canImp.value) return
  try {
    await loadImpRef()
    const bid = list.filter((c) => !c.op && !cardRows.has(c.id))
    if (bid.length) {
      const { data, error } = await db.rpc('lite_card_prices', { p_ids: bid.map((c) => c.id) })
      if (error) throw error
      for (const r of data || []) cardRows.set(r.id, r)
      for (const c of bid) if (!cardRows.has(c.id)) cardRows.set(c.id, {})
    }
    cardTick.value++
  } catch { canImp.value = false }      // not allowed (customer) or failing: no import price on the cards, the cars still show
}
function impOf(c: any): { kind: 'amt' | 'pick' | 'none' | 'nocomp'; myr?: number; few?: boolean } | null {
  void cardTick.value
  const ref_ = dutyRef.value, fees = cardFees.value
  if (!canImp.value || !ref_ || !fees || !(rate.value > 0)) return null
  const row = cardRows.get(c.id)
  if (!c.op && !row) return null
  if (!c.op && row && 'price_jpy' in row && row.price_jpy == null) return { kind: 'nocomp' }      // nothing like this car was sold
  const tried = back.get(c.id)?.duty      // the docket and month tried on the back of the card
  let duty: number | null = tried != null ? Number(tried) : row?.duty_myr != null ? Number(row.duty_myr) : null
  if (duty == null) {
    const own = c.op && c.docket_id ? ref_.dockets.find((d) => d.id === c.docket_id) : null
    const pool = own ? [own] : docketPool(ref_.dockets, c).pool
    if (!pool.length) return { kind: 'none' }
    if (pool.length > 1) return { kind: 'pick' }
    const month = dutyMonth(c.mfg_year, c.mfg_month)
    if (!c.mfg_year || !month) return null
    const d = pool[0]!
    if (d.currency_code && d.currency_code !== 'JPY') return null
    duty = calcDuty({ docket: d, mfgYear: c.mfg_year, mfgMonth: month, rate: rate.value, rates: ref_.rates, standardFare: ref_.currencies.find((x: any) => x.code === 'JPY')?.standard_fare_myr ?? undefined, vehicleType: 'car', cc: d.cc ? undefined : c.engine_cc || undefined }).dutyMyr
  }
  const jpy = c.op ? (c.price_jpy > 0 ? Number(c.price_jpy) : null) : nn(row?.price_jpy)
  if (!jpy || duty == null) return null
  const p = offerPricing({ historyJpy: jpy, rate: rate.value, dutyMyr: duty, portMyr: fees.port, inlandMyr: fees.inland, apFeeMyr: fees.apFee, onePrice: !!c.op })
  return p.importMyr != null ? { kind: 'amt', myr: p.importMyr, few: !c.op && !!row?.few } : null
}
// ── The back of a card: the auction sheet, a docket and the registration month, and the import price they give (looking only; staff can also save the docket) ──
const LinkTag = resolveComponent('NuxtLink')
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const regYears = Array.from({ length: 40 }, (_, i) => new Date().getFullYear() - i)
const back = reactive(new Map<string, any>()), turn = reactive(new Map<string, string>()), sheetView = ref('')
const dkSave = useDocketSave()
const bk = (id: string) => back.get(id)
const isBack = (id: string) => !!back.get(id)?.flipped
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms))
const still = () => typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches
async function spin(id: string, change: () => void) {      // turn the card edge-on, change the face, turn it back
  if (still()) { change(); return }
  turn.set(id, 'out'); await pause(190); change(); turn.set(id, 'in'); await pause(230); turn.delete(id)
}
async function openBack(c: any) {
  if (!back.has(c.id)) back.set(c.id, reactive({ flipped: false, lot: null, docketId: '', search: '', month: 0, year: 0, duty: null, busy: false, err: '', saved: '' }))
  const b = back.get(c.id)
  const loadIt = (async () => {
    if (b.lot) return
    try {
      const [l, d] = await Promise.all([db.from(c.op ? 'one_price_lots' : 'lots').select('*').eq('id', c.id).maybeSingle(), c.op ? Promise.resolve({ data: null as any }) : db.from('lot_docket_decisions').select('docket_id').eq('lot_id', c.id).maybeSingle()])
      if (l.error) throw l.error
      b.lot = l.data || null
      if (!b.lot) { b.err = 'This car could not be loaded.'; return }
      b.month = Number(b.lot.mfg_month || b.lot.first_reg_month) || 0; b.year = Number(b.lot.mfg_year) || 0
      const pool = cands(c, b)
      b.docketId = d.data?.docket_id || (c.op && b.lot.docket_id) || (pool.length === 1 ? pool[0]!.id : '')
      b.saved = d.data?.docket_id || ''
      recalc(c)
    } catch (e: any) { b.err = e.message }
  })()
  await spin(c.id, () => { b.flipped = true })
  await loadIt
}
async function closeBack(c: any) { const b = back.get(c.id); if (b) await spin(c.id, () => { b.flipped = false }) }
const dockOf = (c: any) => dutyRef.value?.dockets.find((d) => d.id === back.get(c.id)?.docketId) || null
function cands(c: any, b = back.get(c.id)): Docket[] {
  const all = dutyRef.value?.dockets || []
  const s = String(b?.search || '').trim().toUpperCase(), brand = docketBrand(c.brand)
  if (!s) { const p = docketPool(all, { ...c, ...(b?.lot || {}) }).pool; if (p.length) return p.slice(0, 40) }
  const hit = all.filter((d) => docketBrand(d.brand) === brand && (!d.currency_code || d.currency_code === 'JPY') && (!s || d.model.toUpperCase().includes(s))).slice(0, 40)
  const sel = all.find((d) => d.id === b?.docketId)
  return sel && !hit.some((d) => d.id === sel.id) ? [sel, ...hit] : hit
}
function recalc(c: any) {
  const b = back.get(c.id), ref_ = dutyRef.value, d = dockOf(c)
  if (!b || !ref_) return
  b.err = ''
  if (!d || !b.year || !b.month || !(rate.value > 0)) { b.duty = null; cardTick.value++; return }
  try {
    b.duty = calcDuty({ docket: d, mfgYear: b.year, mfgMonth: b.month, rate: rate.value, rates: ref_.rates, standardFare: ref_.currencies.find((x: any) => x.code === 'JPY')?.standard_fare_myr ?? undefined, vehicleType: 'car', cc: d.cc ? undefined : c.engine_cc || undefined }).dutyMyr
  } catch (e: any) { b.duty = null; b.err = 'The duty cannot be worked out with this docket: ' + e.message }
  cardTick.value++
}
async function saveBack(c: any) {
  const b = back.get(c.id), d = dockOf(c)
  if (!b || !d) return
  const lot = { ...b.lot, mfg_year: b.year, mfg_month: b.month, pickedMonth: !(b.lot.mfg_month || b.lot.first_reg_month) ? b.month : 0 }
  b.err = ''
  try { if (!(await dkSave.confirm(d, lot, b.duty))) return } catch (e: any) { b.err = e.message; return }
  b.busy = true
  try {
    await dkSave.save(d, lot)
    b.saved = d.id; flags.set(c.id, { docket: true })
    cardRows.delete(c.id); await loadCardPrices([c])
    recalc(c)
  } catch (e: any) { b.err = e.message } finally { b.busy = false }
}
const onEsc = (e: KeyboardEvent) => { if (e.key === 'Escape') sheetView.value = '' }
onMounted(() => window.addEventListener('keydown', onEsc)); onBeforeUnmount(() => window.removeEventListener('keydown', onEsc))
const listBack = useListRestore('aim-cars', () => cars.value.length, () => total.value, more)      // Back from a car returns to the same place in the list
const years = Array.from({ length: 12 }, (_, i) => new Date().getFullYear() - i)
const left = (iso: string) => timeLeft(iso, now.value).label
const closes = (iso: string) => closesInfo(iso, now.value).text
const glassCls = (iso: string) => { const c = closesInfo(iso, now.value).cls; return c === 'late' || c === 'soon' ? 'warn' : c === 'unknown' || c === 'closed' ? 'off' : '' }

/** One price cars (a fixed price, no bidding): same card shape as a bidding car */
/** The search box: every word typed must be found in the make, model, trim or chassis code (FL5 finds a Civic Type R). A letter on its own, like the R of "type r", belongs to the word before it. */
function searchWords(raw: string): string[] {
  const out: string[] = []
  for (const w of raw.replace(/[,()%*\\"]/g, ' ').split(/\s+/).filter(Boolean)) { if (w.length === 1 && out.length) out[out.length - 1] += ' ' + w; else out.push(w) }
  return out
}
function applySearch(query: any, cols: string[]) {
  for (const w of searchWords(q.value)) query = query.or(cols.map((c) => `${c}.ilike.%${w}%`).join(','))
  return query
}
async function fetchOnePrice(from: number) {
  let query = openOffers(db.from('one_price_lots').select('id,brand,model,grade,auction_grade,mfg_year,mfg_month,mileage_km,venue,price_jpy,photos,deadline,needs_review,docket_id,engine_cc,transmission', { count: 'exact' }))
  if (platform.value) query = query.eq('source', platform.value)
  if (brand.value) query = query.eq('brand', brand.value)
  if (brand.value && model.value) query = query.eq(modelColumn(kind.value), model.value)
  query = applySearch(query, ['model', 'brand', 'grade', 'model_code', 'chassis_no'])      // One price keeps the trim ("TYPE R ...") in its own column
  if (yearFrom.value) query = query.gte('mfg_year', yearFrom.value)
  if (yearTo.value) query = query.lte('mfg_year', yearTo.value)
  if (maxRm.value && rate.value > 0) query = query.lte('price_jpy', Math.round(maxRm.value / rate.value))
  const order: Record<string, [string, boolean]> = { closing: ['deadline', true], price_asc: ['price_jpy', true], price_desc: ['price_jpy', false], year_desc: ['mfg_year', false], km_asc: ['mileage_km', true] }
  const [col, asc] = order[sort.value] || order.closing!
  const { data, error, count } = await query.order(col, { ascending: asc, nullsFirst: false }).order('id').range(from, from + PAGE - 1)      // the id: many cars share a value, and without it a car comes on two pages and another on none
  if (error) throw error
  total.value = count || 0
  const rows = (data || []).map((r: any) => ({ ...r, op: true, model: trimmedName(r.model, r.grade), grade: r.auction_grade, start_price_jpy: r.price_jpy, bid_deadline: r.deadline }))
  quietly(() => loadCardPrices(rows)).catch(() => {})
  return rows
}
async function fetchPage(from: number) {
  if (kind.value === 'one_price') return fetchOnePrice(from)
  // one embedded join per chosen feature (all of them must be on the car); the text search runs on the sheet text
  const emb = hasFeature('feature_search') ? featKeys.value.map((_, i) => `, f${i}:lot_features!inner(key)`).join('') : ''
  let query = db.from('lots').select('id,brand,model,grade,mfg_year,mfg_month,mileage_km,venue,start_price_jpy,photos,bid_deadline,engine_cc,transmission' + emb, { count: 'exact' }).gt('bid_deadline', new Date().toISOString()).eq('my_eligible', true)
  if (hasFeature('feature_search')) {
    featKeys.value.forEach((k, i) => { query = query.eq(`f${i}.key`, k) })
    if (ftext.value.trim()) query = query.textSearch('search', ftext.value.trim(), { config: 'simple', type: 'websearch' })
  }
  const ap = activePref.value
  if (ap) {
    if (ap.brands?.length) query = query.in('brand', ap.brands.map((b: string) => b.toUpperCase()))
    if (ap.models?.length) query = query.or(ap.models.map((m: string) => `model.ilike.%${m.replace(/[,()%]/g, ' ')}%`).join(','))
    if (ap.year_from) query = query.gte('mfg_year', ap.year_from)
    if (ap.year_to) query = query.lte('mfg_year', ap.year_to)
    if (ap.max_price_myr && rate.value > 0) query = query.lte('start_price_jpy', Math.round(Number(ap.max_price_myr) / rate.value))
    if (ap.min_score != null) { const min = Number(ap.min_score); query = query.in('grade', SCORE_ORDER.filter((s) => (s === 'S' ? 7 : Number(s)) >= min)) }
  }
  if (platform.value) query = query.eq('source', platform.value)
  if (brand.value) query = query.eq('brand', brand.value)
  if (brand.value && model.value) query = query.eq(modelColumn(kind.value), model.value)
  query = applySearch(query, ['model', 'brand', 'model_code', 'chassis_no'])
  if (yearFrom.value) query = query.gte('mfg_year', yearFrom.value)
  if (yearTo.value) query = query.lte('mfg_year', yearTo.value)
  if (maxRm.value && rate.value > 0) query = query.lte('start_price_jpy', Math.round(maxRm.value / rate.value))
  const order: Record<string, [string, boolean]> = { closing: ['bid_deadline', true], price_asc: ['start_price_jpy', true], price_desc: ['start_price_jpy', false], year_desc: ['mfg_year', false], km_asc: ['mileage_km', true] }
  const [col, asc] = order[sort.value] || order.closing!
  const { data, error, count } = await query.order(col, { ascending: asc, nullsFirst: false }).order('id').range(from, from + PAGE - 1)      // the id: many cars share a value, and without it a car comes on two pages and another on none
  if (error) throw error
  total.value = count || 0
  // the extras behind the list (card flags, import prices, margins) fill in quietly: no loading box while they come
  quietly(() => flags.load((data || []).map((r: any) => r.id))).catch(() => {})
  quietly(() => loadCardPrices(data || [])).catch(() => {})
  if (hasFeature('margin_tools')) quietly(() => board.loadFor(data || [])).catch(() => {})      // the margin for the cars on screen only, not all 10,000+ open cars
  return data || []
}
// ── Find by feature (Member plan): what is on the car, read from its auction sheet. The cars page filters on it; the cards do not show it, the car page does ──
const featKeys = computed(() => feat.value.split(',').filter(Boolean))
const nFeat = computed(() => featKeys.value.length)
const fOpen = ref(false), fLoad = ref(false), fErr = ref(''), draft = ref(new Set<string>()), dText = ref(''), dFind = ref('')
const featRows = useState<{ key: string; brand: string }[] | null>('cars-feature-rows', () => null)
// the names of the features the dictionary has learned from the sheets (none before database update 69)
const learnedNames = useState<Map<string, string>>('feature-words', () => new Map())
const nameOf = (key: string) => learnedNames.value.get(key) || featureLabel(key)
async function loadLearned() {
  const m = new Map<string, string>()
  for (let from = 0; ; from += 1000) {
    const { data, error } = await db.from('feature_dictionary').select('key,label').eq('active', true).eq('confirmed', true).order('word').range(from, from + 999)
    if (error) return
    for (const r of (data || []) as any[]) if (!m.has(r.key)) m.set(r.key, r.label)
    if ((data || []).length < 1000) break
  }
  learnedNames.value = m
}
onMounted(() => { if (featKeys.value.some((k) => k.startsWith('x:'))) loadLearned() })
async function openFeat() {
  fOpen.value = true; fErr.value = ''; dFind.value = ''; draft.value = new Set(featKeys.value); dText.value = ftext.value
  loadLearned()
  if (featRows.value) return
  fLoad.value = true
  try {
    const rows: { key: string; brand: string }[] = []
    for (let from = 0; ; from += 1000) {
      const { data, error } = await db.from('lot_features').select('key,lots!inner(bid_deadline,brand,my_eligible)').gt('lots.bid_deadline', new Date().toISOString()).eq('lots.my_eligible', true).order('lot_id').order('key').range(from, from + 999)
      if (error) throw error
      for (const r of (data || []) as any[]) rows.push({ key: r.key, brand: r.lots?.brand })
      if ((data || []).length < 1000) break
    }
    featRows.value = rows
  } catch (e: any) { fErr.value = e.message } finally { fLoad.value = false }
}
const chips = computed(() => {
  const c = new Map<string, number>()
  for (const r of featRows.value || []) { if (brand.value && r.brand !== brand.value) continue; c.set(r.key, (c.get(r.key) || 0) + 1) }
  const f = dFind.value.trim().toLowerCase()
  return [...c.entries()].filter(([k, n]) => CATALOG.some((d) => d.key === k) || (n >= 3 && learnedNames.value.has(k))).map(([key, n]) => ({ key, n, label: nameOf(key) })).filter((x) => !f || x.label.toLowerCase().includes(f) || draft.value.has(x.key)).sort((a, b) => b.n - a.n)
})
function toggleDraft(k: string) { const s = new Set(draft.value); s.has(k) ? s.delete(k) : s.add(k); draft.value = s }
// the cross in the sheet-text box: empties it and, when a text search is on, drops it and refreshes the list (the pop-up stays open)
async function clearText() { dText.value = ''; if (ftext.value) { ftext.value = ''; await reload() } }
async function applyFeat() { feat.value = [...draft.value].join(','); ftext.value = dText.value.trim(); fOpen.value = false; await reload() }
async function clearFeat() { feat.value = ''; ftext.value = ''; await reload() }
// "Hide viewed": the cars opened before are left out; the page loads more by itself until it has a screenful
const shown = computed(() => (hide.value ? cars.value.filter((c) => !viewed.has(c.id)) : cars.value))
let autoMore = 0
vueWatch([shown, loading], async () => { if (hide.value && !loading.value && shown.value.length < 12 && cars.value.length < total.value && autoMore < 6) { autoMore++; await more() } })
function setHide(v: number) { hide.value = v; reload() }
async function reload() { autoMore = 0; prefId.value = activePref.value?.id || ''; url.save(); loading.value = true; reloading.value = true; err.value = ''; try { cars.value = await quietly(() => fetchPage(0)) } catch (e: any) { err.value = e.message } finally { loading.value = false; reloading.value = false } }      // quietly: this page shows its own "Loading ..." and dims the cars, so no loading box on top
async function more() { loading.value = true; try { cars.value = [...cars.value, ...(await quietly(() => fetchPage(cars.value.length)))] } catch (e: any) { err.value = e.message } finally { loading.value = false } }

onMounted(async () => {
  try { const c = localStorage.getItem('cars-currency'); if (c === 'RM' || c === 'JPY') cur.value = c } catch { /* private mode */ }
  url.restore(); viewed.load()
  watch.load().catch(() => {})
  recs.load().catch(() => {})
  try {
    await loadRate()
    await loadPrefs()
  } catch (e: any) { err.value = e.message }
  quietly(() => Promise.all([loadBrands(kind.value), loadModels(kind.value, brand.value)])).catch(listError)      // quietly: the lists fill in behind the page, no loading box
  await reload()
  await listBack.restore()
})
</script>

<style scoped>
.filters { display: flex; flex-wrap: wrap; gap: 10px; }
.sbox { position: relative; flex: 1; min-width: 180px; display: flex; } .sbox input { width: 100%; padding-right: 36px; }
.mbox { margin-bottom: 8px; } .mbox input { margin: 0; }
.clr { position: absolute; right: 6px; top: 50%; transform: translateY(-50%); width: 24px; height: 24px; border-radius: 50%; border: 0; background: var(--s3); color: var(--mu); cursor: pointer; display: grid; place-items: center; padding: 0; }
.clr svg { width: 11px; height: 11px; display: block; } .clr:hover, .clr:focus-visible { background: var(--ac); color: var(--onac, #1a0b05); }
.cars { grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); row-gap: 0; }
.car { padding: 0; overflow: hidden; color: inherit; text-decoration: none; transition: border-color .2s; display: grid; grid-template-rows: subgrid; grid-row: span 6; row-gap: 0; margin-bottom: 16px; }
.car:hover { border-color: var(--ac); }
.ph { aspect-ratio: 4 / 3; background: var(--s2); display: grid; place-items: center; color: var(--mu2); font-size: 12px; overflow: hidden; }
.ph img { width: 100%; height: 100%; object-fit: cover; display: block; }
.body { display: contents; }
.body > * { padding-left: 14px; padding-right: 14px; }
.body > * { grid-column: 1; }
.flrow { grid-row: 2 / span 2; grid-column: 1; justify-self: end; align-self: start; padding-top: 10px; display: flex; z-index: 1; } .plabel { grid-row: 2; padding-top: 12px; } .price { grid-row: 3; } .mg { grid-row: 4; }
.car > .body > .name { grid-row: 5; } .pills { grid-row: 6; display: flex; flex-wrap: wrap; align-items: center; gap: 5px; padding-top: 6px; padding-bottom: 14px; }
.cpill { display: inline-flex; align-items: center; white-space: nowrap; font-size: 11px; font-weight: 600; padding: 3px 8px; border-radius: 999px; background: var(--s3); color: var(--tx); border: 1px solid var(--line); }
.price { font-size: 19px; font-weight: 800; }
.name { font-weight: 600; margin: 2px 0; }
.car.seen .name { color: var(--ac2); font-weight: 400; text-decoration: underline; text-underline-offset: 3px; }
.ph { position: relative; }
.star.low { top: 46px; }
.star { position: absolute; z-index: 3; top: 8px; right: 8px; width: 34px; height: 34px; border-radius: 50%; border: 0; background: rgba(0,0,0,.55); color: #fff; padding: 0; line-height: 1; cursor: pointer; display: flex; align-items: center; justify-content: center; }
.star :deep(svg) { width: 19px; height: 19px; }
.star.on { color: var(--ac); }
.prefs { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin-bottom: 10px; }
.rec { position: absolute; z-index: 3; top: 8px; right: 8px; border: 0; border-radius: 16px; background: rgba(0,0,0,.6); backdrop-filter: blur(6px); color: #fff; font-size: 12px; font-weight: 600; padding: 6px 10px; cursor: pointer; }
.rec.on { background: var(--ac); color: #000; }
/* glass badges on the photo: venue top-left, closing time bottom-left */
.gl { position: absolute; z-index: 3; left: 8px; max-width: calc(100% - 100px); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 11.5px; font-weight: 600; line-height: 1; padding: 6px 10px; border-radius: 16px; background: rgba(0,0,0,.6); backdrop-filter: blur(6px); border: 1px solid rgba(255,255,255,.14); pointer-events: none; }
.gl.loc { top: 8px; color: #fff; }
.gl.tm { bottom: 8px; color: var(--ac2); } .gl.tm.warn { color: #ff6b6b; } .gl.tm.off { color: var(--mu); }
/* Est. import price: an orange wipe over the whole photo on hover, the same motion as the sidebar pill (fast leading edge, slower trailing edge) */
.estov { position: absolute; inset: 0; z-index: 2; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px; text-align: center; pointer-events: none; color: var(--onac, #1a0b05); background: linear-gradient(135deg, var(--ac2), var(--ac)); clip-path: inset(0 100% 0 0); transition: clip-path .55s cubic-bezier(.645, .045, .355, 1); }
.estov > * { opacity: 0; transform: translateY(10px); transition: opacity .2s ease, transform .2s ease; }
.estov .el { font-size: 12px; font-weight: 700; letter-spacing: .06em; text-transform: uppercase; } .estov .ev { font-size: 28px; font-weight: 800; letter-spacing: -.5px; } .estov .es { font-size: 11.5px; font-weight: 600; }
@media (hover: hover) {
  .car:hover .estov { clip-path: inset(0 0 0 0); transition: clip-path .36s cubic-bezier(.215, .61, .355, 1); }
  .car:hover .estov > * { opacity: 1; transform: none; transition: opacity .3s ease .16s, transform .4s cubic-bezier(.215, .61, .355, 1) .16s; }
  .car:hover .estov > .ev { transition-delay: .24s; } .car:hover .estov > .es { transition-delay: .32s; }
}
.estchip { display: none; }
@media (hover: none) { .estov { display: none; } .estchip { display: block; left: auto; right: 8px; bottom: 8px; max-width: 52%; color: var(--ac2); font-weight: 700; } .gl.tm { max-width: 44%; } }
.featbtn { display: inline-flex; align-items: center; gap: 6px; } .flock { display: inline-grid; place-items: center; color: var(--ac2); } .featbtn .flock :deep(svg) { width: 14px; height: 14px; } .featbtn svg { width: 15px; height: 15px; } .featbtn.on { border-color: var(--ac); color: var(--ac2); }
.fx { display: none; background: var(--ac); color: var(--onac, #1a0b05); border-radius: 999px; width: 18px; height: 18px; font-size: 10px; font-weight: 800; place-items: center; line-height: 1; }
.featbtn:hover .fx, .fx:focus { display: inline-grid; } .featbtn:hover .fcount, .featbtn:has(.fx:focus) .fcount { display: none; }
@media (hover: none) { .fx { display: inline-grid; } .fcount { display: none; } }
.fcount { background: var(--ac); color: var(--onac, #1a0b05); border-radius: 999px; font-size: 11px; font-weight: 700; padding: 1px 7px; }
.lnkbtn { background: none; border: 0; padding: 0; color: var(--ac2); cursor: pointer; text-decoration: underline; font: inherit; }
.mbg { position: fixed; inset: 0; z-index: 60; background: rgba(0, 0, 0, .62); display: grid; place-items: center; padding: 16px; }
.modal { width: min(660px, 100%); max-height: 86vh; display: flex; flex-direction: column; gap: 10px; }
.mhead { display: flex; justify-content: space-between; align-items: center; } .mhead h2 { margin: 0; } .x { background: none; border: 0; color: var(--mu); font-size: 18px; cursor: pointer; }
.mbody { overflow: auto; min-height: 120px; flex: 1; padding: 2px 0; } .chip.tag small { opacity: .7; }
.mfoot { display: flex; justify-content: space-between; gap: 10px; }
.cur { display: inline-flex; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
.cur button { background: transparent; border: 0; color: inherit; padding: 6px 14px; cursor: pointer; font-weight: 600; }
.cur button.on { background: var(--ac); color: #000; }
.plabel { font-size: 11.5px; color: var(--mu); line-height: 1.2; }
.mg { font-size: 13px; font-weight: 700; margin: 2px 0; }
/* the flip button and the back of a card */
.flipb { margin-left: auto; display: inline-flex; align-items: center; gap: 2px; height: 24px; padding: 0 6px 0 10px; border-radius: 999px; border: 1px solid var(--line); background: transparent; color: var(--ac2); font: inherit; font-size: 11px; font-weight: 700; cursor: pointer; white-space: nowrap; }
.flipb:hover, .flipb:focus-visible { border-color: var(--ac); color: var(--ac); } .flipb.on { background: var(--acbg); border-color: var(--ac); color: var(--ac); }
.car { position: relative; transform-origin: center; }
.car.turn-out { transform: perspective(900px) rotateY(90deg); transition: transform .19s ease-in; }
.car.turn-in { animation: turnin .23s ease-out; }
@keyframes turnin { from { transform: perspective(900px) rotateY(-90deg); } to { transform: perspective(900px) rotateY(0); } }
@media (prefers-reduced-motion: reduce) { .car.turn-out, .car.turn-in { transform: none; transition: none; animation: none; } }
.back { position: absolute; inset: 0; z-index: 6; background: var(--s1); border-radius: inherit; padding: 10px 12px; display: flex; flex-direction: column; gap: 6px; overflow-y: auto; cursor: default; color: var(--tx); text-align: left; }
.bhead { display: flex; align-items: flex-start; justify-content: space-between; gap: 8px; } .bt { font-size: 13px; line-height: 1.25; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; } .bx { background: none; border: 0; color: var(--mu); font-size: 17px; cursor: pointer; padding: 0 2px; line-height: 1; } .bx:hover { color: var(--ac); }
.bsheet { position: relative; display: block; width: 100%; height: 68px; flex: none; padding: 0; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; background: #fff; cursor: zoom-in; }
.bsheet img { width: 100%; height: 100%; object-fit: cover; object-position: top; display: block; }
.bsheet span { position: absolute; left: 0; right: 0; bottom: 0; background: rgba(0, 0, 0, .65); color: #fff; font-size: 11px; padding: 4px 8px; text-align: left; }
.bnosheet { padding: 8px 0; }
.bf { display: grid; gap: 3px; font-size: 11.5px; color: var(--mu); } .bf select { width: 100%; min-width: 0; height: 32px; font-size: 13px; }
.bmon { grid-template-columns: auto 1fr 1fr; align-items: center; gap: 6px; } .bmon span { grid-column: 1 / -1; }
.bmon { grid-template-columns: 1fr 1fr; }
.bsearch { width: 100%; height: 30px; font-size: 12.5px; box-sizing: border-box; }
.bres { margin-top: auto; flex: none; border-radius: 10px; background: linear-gradient(135deg, var(--ac2), var(--ac)); color: var(--onac, #1a0b05); padding: 8px; display: grid; gap: 2px; text-align: center; }
.bres:has(> .muted) { background: var(--s2); color: var(--mu); }
.bres .el { font-size: 11px; font-weight: 700; letter-spacing: .06em; text-transform: uppercase; } .bres b { font-size: 22px; font-weight: 800; letter-spacing: -.4px; } .bres .es { font-size: 11px; font-weight: 600; }
.bsave { width: 100%; height: 32px; } .bnote { margin: 0; font-size: 11px; line-height: 1.25; }
.sv { position: fixed; inset: 0; z-index: 3000; background: rgba(0, 0, 0, .92); display: flex; flex-direction: column; }
.svx { align-self: flex-end; margin: 12px 14px 4px; width: 40px; height: 40px; border-radius: 50%; border: 0; background: rgba(255, 255, 255, .15); color: #fff; font-size: 18px; cursor: pointer; flex: none; }
.svbox { flex: 1; overflow: auto; padding: 0 12px 16px; display: flex; justify-content: center; } .svbox img { width: min(1100px, 100%); height: auto; align-self: flex-start; background: #fff; border-radius: 6px; }
@media (max-width: 760px) {
  .hidem { display: none; } h1 { margin-bottom: 10px; }
  .filters > .btn { flex: 1 1 calc(50% - 5px); } .filters > .cur { flex: 1 1 auto; } .filters > .cur button { flex: 1; white-space: nowrap; padding: 6px 10px; } .featbtn { justify-content: center; }
}
@media (max-width: 760px) { .pills { flex-wrap: wrap; } .cars { grid-template-columns: 1fr 1fr; gap: 10px; } .filters input, .filters select { flex: 1 1 140px; } }
@media (max-width: 460px) { .cars { grid-template-columns: 1fr; } }
.cars.reloading { position: relative; min-height: 260px; }
.cars.reloading > .card { opacity: .35; filter: saturate(.6); transition: opacity .2s; pointer-events: none; }
.ldov { position: absolute; inset: 0; z-index: 6; display: flex; justify-content: center; align-items: flex-start; padding-top: 70px; pointer-events: none; }
.ldc { position: sticky; top: 110px; display: flex; align-items: center; gap: 2px; padding: 14px 22px; border-radius: 16px; border: 1px solid var(--ac); background: color-mix(in srgb, var(--s1, #15161b) 94%, transparent); box-shadow: 0 10px 34px rgba(0, 0, 0, .5); }
.ldc span:last-child { display: flex; flex-direction: column; } .ldc b { font-size: 15px; } .ldc small { color: var(--mu); font-size: 12.5px; }
</style>
