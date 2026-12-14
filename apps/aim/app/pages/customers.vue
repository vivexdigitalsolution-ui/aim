
<template>
  <div>
    <h1>Walk-in customers</h1>
    <p class="sub">Could not close the customer in the shop? Pick the one model they want, set your margin, and send them a link. No login. They browse the open cars of that model on their own phone and see one import price per car. When they like one, they tap WhatsApp to you. When the time is up the link stops working and shows a polite screen with your WhatsApp.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="made && made.edited" class="okmsg" style="margin-bottom: 12px"><b>Link for {{ made.label }} saved: {{ made.cars }} car(s) on it now.</b> The link is the same, so nothing needs to be sent again.</div>

    <div v-if="editing" class="card sect editbox">
      <h2>Editing the link for {{ editing.label }}</h2>
      <p class="muted small" style="margin: 0 0 10px">The link stays the same, so the customer sees the change when they open it again. Untick a car to take it off. To add cars (bidding or One price), search in step 2 and keep them ticked, then save.</p>
      <div class="list">
        <div v-for="c in editCars" :key="c.car_key" class="cr" :class="{ off: gone.has(c.car_key) }">
          <div class="mid"><span class="kb" :class="{ op: !!c.one_price_id }">{{ c.one_price_id ? 'One price' : 'Bidding' }}</span> <b>{{ c.snap.title }}</b>
            <div class="muted small">{{ [c.snap.year, c.snap.km != null ? Number(c.snap.km).toLocaleString('en-US') + ' km' : null, c.snap.venue].filter(Boolean).join(' · ') }}</div></div>
          <div class="col r">Customer sees<b class="ac">RM {{ myr(c.snap.total_myr) }}</b></div>
          <button class="btn ghost sm" type="button" @click="toggleGone(c.car_key)">{{ gone.has(c.car_key) ? 'Keep it' : 'Take off' }}</button>
        </div>
      </div>
      <div class="row wrap" style="gap: 8px; margin-top: 12px; justify-content: flex-start"><button class="btn ghost sm" @click="stopEdit">Cancel editing</button></div>
    </div>

    <div v-if="!editing" class="card sect">
      <h2><span class="ac">Step 1</span> Customer</h2>
      <div class="g4">
        <label class="f">Name *<input v-model="f.label" placeholder="Mr Tan" maxlength="120" /></label>
        <label class="f">Customer WhatsApp<input v-model="f.phone" inputmode="tel" placeholder="60123456789" maxlength="24" /></label>
        <label class="f">Link works for<select v-model.number="f.hours" aria-label="Hours the link works"><option v-for="h in HOURS" :key="h[0]" :value="h[0]">{{ h[1] }}</option></select></label>
        <label class="f">Our WhatsApp number *<input v-model="f.wa" inputmode="tel" placeholder="60123456789" :aria-invalid="!waOk" /></label>
      </div>
      <p class="muted small" style="margin: 10px 0 0">When the time is up the link ends by itself. The WhatsApp buttons on the customer's page go to our number.</p>
    </div>

    <div class="card sect">
      <h2><span class="ac">Step 2</span> Pick the one model he wants</h2>
      <p class="muted small" style="margin: 0 0 10px">Same search and filters as the Cars page. Bidding and One price cars come up together; change that with the first box on the right.</p>
      <div class="filters">
        <div class="sbox"><input v-model="q" placeholder="Search make or model" @keyup.enter="search" /><button v-if="q" class="clr" type="button" aria-label="Clear the search" title="Clear" @click="clearQ"><svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" /></svg></button></div>
        <select v-model="kindSel" class="kindsel" aria-label="Type of sale" @change="kindChanged"><option value="both">Bidding + One price</option><option value="bidding">Bidding only</option><option value="one_price">One price only</option></select>
        <select v-model="brand" aria-label="Make" @change="brandChanged"><option value="">All makes</option><option v-for="b in brandOptions" :key="b" :value="b">{{ b }}</option></select>
        <select v-model="model" class="wide" aria-label="Model" :disabled="!brand" :title="brand ? '' : 'Choose a make first'" @change="search"><option value="">{{ !brand ? 'Select a make first' : modelsLoading ? 'Loading models ...' : 'All models' }}</option><option v-for="m in modelOptions" :key="m" :value="m">{{ m }}</option></select>
        <select v-model.number="yearFrom" aria-label="Year from" @change="search"><option :value="0">Year from</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
        <select v-model.number="yearTo" aria-label="Year to" @change="search"><option :value="0">Year to</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
        <NumInput v-model="maxRm" class="maxp" placeholder="Max price RM" style="width: 100%" @keyup.enter="search" />
        <button class="btn sbtn" :disabled="searching" @click="search">Search</button>
      </div>
      <div v-if="searched" class="muted small" style="margin-top: 10px">{{ searching ? 'Looking ...' : total + ' open car' + (total === 1 ? '' : 's') + ' match' + (total === 1 ? 'es' : '') + (total > rows.length ? ' (the first ' + rows.length + ' are shown: narrow the search)' : '') }}</div>
    </div>

    <div v-if="searching" class="muted" style="margin: 14px 2px"><span class="spin" aria-hidden="true"></span>Looking for the cars and working out their prices ...</div>

    <div v-if="searched && !searching && rows.length" class="card sect">
      <h2><span class="ac">Step 3</span> Your margin and the cars to show</h2>
      <div class="row wrap" style="gap: 14px; align-items: flex-end; justify-content: flex-start">
        <div class="f">Margin on the import price
          <div class="row" style="gap: 8px; justify-content: flex-start">
            <NumInput v-if="mode === 'amt'" v-model="amt" style="width: 130px" aria-label="Margin in RM" />
            <NumInput v-else v-model="pct" decimal style="width: 110px" aria-label="Margin in percent" />
            <div class="cur" role="group" aria-label="Margin type"><button :class="{ on: mode === 'pct' }" @click="mode = 'pct'">%</button><button :class="{ on: mode === 'amt' }" @click="mode = 'amt'">RM amount</button></div>
          </div>
        </div>
        <div class="muted small mnote">Same as the CarzNexus recon calculator, "on Import Price": {{ mode === 'pct' ? (pct || 0) + '% of each car\'s import price, rounded to RM 10' : 'a fixed RM ' + myr(amt || 0) + ' on every car' }}. Change one car on its row. The customer never sees it: it is added into the Car price.</div>
        <div class="row" style="gap: 8px; margin-left: auto">
          <button class="btn ghost sm" @click="tick(true)">Select all</button>
          <button class="btn ghost sm" @click="tick(false)">Untick all</button>
        </div>
      </div>
      <div class="muted small" style="margin: 10px 0 8px">{{ pubRows.length }} of {{ rows.length }} selected{{ nopr ? ' · ' + nopr + ' without a price cannot be shown' : '' }}. Untick a car to skip it.</div>

      <div class="list">
        <div v-for="r in rows" :key="r.key" class="cr" :class="{ off: !r.on || !ok(r) }">
          <input v-model="r.on" type="checkbox" class="ck" :disabled="!ok(r)" :aria-label="'Show ' + r.title" />
          <div class="th shield"><img v-if="photo(r)" :src="photo(r)" loading="lazy" alt="" /><span v-else class="muted small">photo</span></div>
          <button v-if="r.lot.sheet_url" type="button" class="th sht" aria-label="Enlarge the auction sheet" @click="sheetView = r.lot.sheet_url"><img :src="r.lot.sheet_url" alt="Auction sheet" loading="lazy" /><span>Auction sheet</span></button>
          <div class="mid">
            <div><span class="kb" :class="{ op: r.op }">{{ r.op ? 'One price' : 'Bidding' }}</span> <b>{{ r.title }}</b></div>
            <div class="muted small">{{ [r.lot.mfg_year, r.lot.mileage_km != null ? r.lot.mileage_km.toLocaleString('en-US') + ' km' : null, r.lot.grade ? 'Grade ' + r.lot.grade : null, r.lot.venue].filter(Boolean).join(' · ') }}</div>
            <div class="sp"><span v-for="x in specOf(r.lot)" :key="x[0]"><small>{{ x[0] }}</small> <b>{{ x[1] }}</b></span></div>
            <div v-if="!ok(r)" class="muted small warn">No price yet: {{ r.why }}</div>
            <div v-else-if="r.startOnly" class="muted small warn">Starting price only: no comparable sales. Check it.</div>
          </div>
          <div v-if="ok(r)" class="nums">
            <div class="col r">Our import price<b>RM {{ myr(r.p.importMyr) }}</b></div>
            <div class="col"><span class="muted small">Margin RM</span><NumInput v-model="r.own" :placeholder="myr(defMargin(r))" :aria-label="'Margin for ' + r.title" /></div>
            <div class="col r">Customer sees<b class="ac">RM {{ myr(shown(r).total) }}</b></div>
          </div>
          <div class="dkb">
            <div class="dkl">
              <span class="muted small">Docket</span>
              <b>{{ r.docket ? r.docket.model : 'none yet' }}</b>
              <button class="btn ghost sm" type="button" :disabled="r.busy" @click="r.pickOpen = !r.pickOpen">{{ r.pickOpen ? 'Close' : r.docket ? 'Change docket' : 'Choose docket' }}</button>
              <label v-if="r.noMonth" class="mrow"><span class="muted small">Registered month</span>
                <select v-model.number="r.month" aria-label="Registered month" @change="setMonth(r)"><option :value="0">Month</option><option v-for="(m, i) in MONTHS" :key="m" :value="i + 1">{{ m }} {{ r.lot.mfg_year }}</option></select></label>
              <button v-if="r.docket && r.duty != null && needDocket(r).length" class="btn ghost sm" type="button" :disabled="r.busy" @click="useForOthers(r)">Use it for the {{ needDocket(r).length }} other car{{ needDocket(r).length === 1 ? '' : 's' }} without a docket</button>
              <span v-if="r.busy" class="muted small"><span class="spin" aria-hidden="true"></span>Saving ...</span>
            </div>
            <div v-if="r.pickOpen" class="panel">
              <input v-model="r.search" placeholder="Search this make's dockets (name or code)" aria-label="Search dockets" />
              <button v-for="d in dk.candidates(r.lot, r.search)" :key="d.id" class="opt" type="button" :disabled="r.busy" @click="chooseDocket(r, d)"><b>{{ d.model }}</b><span class="muted small">{{ d.cc ? d.cc + ' cc' : '' }}</span></button>
              <p v-if="!dk.candidates(r.lot, r.search).length" class="muted small">No docket found.</p>
            </div>
            <div v-if="r.note" :class="r.noteOk ? 'okmsg' : 'warnbox'">{{ r.note }}</div>
          </div>
        </div>
      </div>

      <div class="row wrap" style="gap: 12px; margin-top: 16px; justify-content: flex-start">
        <button v-if="editing" class="btn" :disabled="busy || !(pubRows.length || gone.size)" @click="saveEdit">Save the link: add {{ pubRows.length }}, take off {{ gone.size }}</button>
        <button v-else class="btn" :disabled="busy || !pubRows.length || !f.label.trim() || !waOk" @click="create">Create link for {{ pubRows.length }} {{ pubRows.length === 1 ? 'car' : 'cars' }}</button>
        <span v-if="editing" class="muted small">The customer's link and end time do not change.</span>
        <span v-else class="muted small">{{ !f.label.trim() ? 'Type the customer\'s name in step 1.' : !waOk ? 'Type our WhatsApp number in step 1.' : 'Then copy the link, or send it on WhatsApp.' }}</span>
      </div>
      <div v-if="made" class="okmsg" style="margin-top: 14px">
        <b v-if="made.edited">Link for {{ made.label }} saved: {{ made.cars }} car(s) on it now.</b>
        <b v-else>Link ready for {{ made.label }}: {{ made.cars }} car(s), works for {{ made.hours }} hours.</b>
        <div class="row wrap" style="gap: 8px; margin-top: 8px; justify-content: flex-start">
          <input :value="made.url" readonly style="flex: 1 1 300px; min-width: 0" @focus="($event.target as HTMLInputElement).select()" />
          <button class="btn ghost sm" @click="copy(made.url)">{{ copiedUrl === made.url ? 'Copied' : 'Copy link' }}</button>
          <a v-if="digits(made.phone)" :href="waCustomer(made)" target="_blank" rel="noopener" class="btn sm lnk">Send on WhatsApp to {{ made.phone }}</a>
        </div>
      </div>
    </div>
    <div v-else-if="searched && !searching" class="card muted" style="margin-top: 14px">No open car matches. Change the search.</div>

    <h2 style="margin: 22px 0 10px">Links sent</h2>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!links.length" class="card muted">None yet.</div>
    <div class="grid">
      <div v-for="p in links" :key="p.id" class="card">
        <div class="row" style="align-items: flex-start">
          <div style="min-width: 0">
            <b>{{ p.label }}</b> <span class="muted small">{{ p.phone }}</span>
            <div class="muted small">{{ p.model || 'cars' }} · {{ p.cars ?? 0 }} cars · margin {{ p.margin_mode === 'pct' ? p.margin_value + '%' : 'RM ' + myr(p.margin_value) }} · made {{ fmtMytDateTime(p.created_at) }}</div>
            <div class="muted small">Made by <b>{{ p.made_by }}</b><template v-if="p.mine"> (you)</template></div>
            <div class="muted small">Opened {{ p.opens }} time{{ p.opens === 1 ? '' : 's' }}<template v-if="p.last_opened_at"> · last {{ fmtMytDateTime(p.last_opened_at) }}</template></div>
          </div>
          <span class="chip" :class="isEnded(p) ? '' : 'ok'">{{ isEnded(p) ? 'ended' : 'ends in ' + endsIn(p) }}</span>
        </div>
        <div class="row wrap" style="gap: 8px; margin-top: 10px; justify-content: flex-start">
          <button class="btn ghost sm" @click="copy(urlOf(p))">{{ copiedUrl === urlOf(p) ? 'Copied' : 'Copy link' }}</button>
          <a v-if="digits(p.phone)" :href="waCustomer({ ...p, url: urlOf(p), hours: p.hours })" target="_blank" rel="noopener" class="btn ghost sm lnk">Send on WhatsApp</a>
          <button v-if="!isEnded(p)" class="btn ghost sm" :disabled="busy" @click="startEdit(p)">Edit cars</button>
          <button class="btn ghost sm" :disabled="busy" @click="extend(p, 24)">+24 h</button>
          <button v-if="!isEnded(p)" class="btn ghost sm down" :disabled="busy" @click="endNow(p)">End now</button>
        </div>
      </div>
    </div>
    <Teleport to="body"><div v-if="sheetView" class="sv" role="dialog" aria-label="Auction sheet" @click.self="sheetView = ''"><button type="button" class="svx" aria-label="Close" @click="sheetView = ''">✕</button><div class="svbox" @click.self="sheetView = ''"><img :src="sheetView" alt="Auction sheet" /></div></div></Teleport>
  </div>
</template>

<script setup lang="ts">
import { offerPricing, fmtMytDateTime, timeLeft, docketPool } from '@aim/core'

const db = useDb()
const board = useMarginBoard()
const now = useNow()
const HOURS: [number, string][] = [[6, '6 hours'], [12, '12 hours'], [24, '1 day'], [48, '2 days'], [72, '3 days'], [168, '7 days']]
const f = reactive({ label: '', phone: '', hours: 48, wa: '' })
const waOk = computed(() => f.wa.replace(/[^0-9]/g, '').length >= 8)
const digits = (s: string) => String(s || '').replace(/[^0-9]/g, '')
const err = ref(''), busy = ref(false), loading = ref(true), searching = ref(false), searched = ref(false)
const myr = (n: number | null | undefined) => (n == null ? '–' : Math.round(Number(n)).toLocaleString('en-US'))

// ── Step 2: the same search and filters as the Cars page (bidding and One price cars) ──
const q = ref(''), brand = ref(''), model = ref(''), yearFrom = ref(0), yearTo = ref(0), maxRm = ref<number | null>(null)
const years = Array.from({ length: 12 }, (_, i) => new Date().getFullYear() - i)
// the make and model lists of the type of sale chosen (both by default: the two lists together)
const kindSel = ref<'both' | 'bidding' | 'one_price'>('both')
const bo = useCarFilterOptions(), po = useCarFilterOptions()
const union = (a: string[], b: string[]) => [...new Set([...a, ...b])].sort((x, y) => x.localeCompare(y, 'en', { numeric: true }))
const brands = computed(() => (kindSel.value === 'bidding' ? bo.brands.value : kindSel.value === 'one_price' ? po.brands.value : union(bo.brands.value, po.brands.value)))
const models = computed(() => (kindSel.value === 'bidding' ? bo.models.value : kindSel.value === 'one_price' ? po.models.value : union(bo.models.value, po.models.value)))
const modelsLoading = computed(() => bo.modelsLoading.value || po.modelsLoading.value)
async function loadBrands() { await quietly(() => Promise.all([kindSel.value !== 'one_price' ? bo.loadBrands('bidding') : null, kindSel.value !== 'bidding' ? po.loadBrands('one_price') : null])) }
async function loadModels(brandName: string) { await quietly(() => Promise.all([kindSel.value !== 'one_price' ? bo.loadModels('bidding', brandName) : null, kindSel.value !== 'bidding' ? po.loadModels('one_price', brandName) : null])) }
async function kindChanged() {
  model.value = ''
  try { await loadBrands() } catch (e: any) { listError(e) }
  if (brand.value && brands.value.length && !brands.value.includes(brand.value)) brand.value = ''
  loadModels(brand.value).catch(listError)
  await search()
}
const brandOptions = computed(() => (brand.value && !brands.value.includes(brand.value) ? [brand.value, ...brands.value] : brands.value))
const modelOptions = computed(() => (model.value && !models.value.includes(model.value) ? [model.value, ...models.value] : models.value))
const listError = (e: any) => { err.value = 'The make and model lists could not be loaded: ' + e.message }
async function brandChanged() { model.value = ''; loadModels(brand.value).catch(listError); await search() }
function clearQ() { q.value = ''; search() }
/** Every word typed must be found in the make, model or chassis code (FL5 finds a Civic Type R). A letter on its own belongs to the word before it. */
function searchWords(raw: string): string[] {
  const out: string[] = []
  for (const w of raw.replace(/[,()%*\\"]/g, ' ').split(/\s+/).filter(Boolean)) { if (w.length === 1 && out.length) out[out.length - 1] += ' ' + w; else out.push(w) }
  return out
}

const rows = ref<any[]>([]), total = ref(0)
const MAXCARS = 300
const refs = useReference(), dk = useDocketSave()
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
/** The price of one car from its body price and duty (the same sum as the Recommend list). Run again whenever a docket is chosen. */
function reprice(r: any) {
  const f2 = board.fees.value
  r.p = offerPricing({ historyJpy: r.body, rate: board.rate.value, dutyMyr: r.duty, portMyr: f2.portMyr, inlandMyr: f2.inlandMyr, apFeeMyr: f2.apFeeMyr, onePrice: !!r.op })
  r.why = !r.body ? (r.op ? 'the One price is not set yet' : 'no usual winning price or starting price') : r.duty == null ? (r.noMonth && !r.month ? 'no docket or registered month yet: choose them below' : 'no docket yet: choose one below') : 'no exchange rate'
}
/** What decides the docket, written out on the row: chassis code, engine size, gearbox, fuel, drive, colour and the registered month. */
const specOf = (l: any): [string, string][] => ([['Chassis', l.model_code], ['Engine', l.engine_cc ? Number(l.engine_cc).toLocaleString('en-US') + ' cc' : null], ['Gearbox', l.transmission], ['Fuel', l.fuel], ['Drive', l.drive], ['Colour', l.color], ['Registered', (l.mfg_month || l.first_reg_month) ? MONTHS[Number(l.mfg_month || l.first_reg_month) - 1] + ' ' + l.mfg_year : null]] as [string, any][]).filter((x) => x[1]) as [string, string][]
const sheetView = ref('')
const onEsc = (e: KeyboardEvent) => { if (e.key === 'Escape') sheetView.value = '' }
onMounted(() => window.addEventListener('keydown', onEsc)); onBeforeUnmount(() => window.removeEventListener('keydown', onEsc))
const monthLot = (r: any) => ({ ...r.lot, mfg_month: r.month || r.lot.mfg_month })
/** A docket chosen on a car: the duty is worked out and the docket is saved at once (the same car uses it next time). */
async function chooseDocket(r: any, d: any, quiet = false) {
  r.busy = true; r.note = ''; r.noteOk = false
  try {
    const lot = monthLot(r), t = await dk.trial(d, lot)
    if (!t.cost) { r.note = 'The duty cannot be worked out with this docket: ' + (t.notes.join('; ') || 'register date or exchange rate missing') + '.'; return }
    if (r.op) {      // a One price car keeps the docket that came with it: this one is used for this link only
      r.docket = d; r.duty = t.cost.duty_myr; r.pickOpen = false; r.search = ''; reprice(r); if (r.p.importMyr != null) r.on = true
      r.note = 'Used for this link. A One price car keeps the docket that came with it, so this is not saved.'; r.noteOk = true
      return
    }
    if (!quiet && !await dk.confirm(d, lot, t.cost.duty_myr)) return      // the person changed their mind: nothing is saved
    const cost = await dk.save(d, { ...lot, pickedMonth: r.noMonth ? r.month : 0 }, 'chosen by staff on the Walk-in page')
    r.docket = d; r.duty = cost ? cost.duty_myr : t.cost.duty_myr; r.pickOpen = false; r.search = ''
    reprice(r); if (r.p.importMyr != null) r.on = true
    r.note = 'Docket saved. Duty RM ' + myr(r.duty) + '. ' + dk.done.message; r.noteOk = true
    board.loaded.value = false
  } catch (e: any) { if (!quiet) r.note = e.message; else throw e } finally { r.busy = false }
}
async function setMonth(r: any) { if (r.docket) await chooseDocket(r, r.docket) }
const needDocket = (r: any) => rows.value.filter((x) => x.key !== r.key && x.duty == null && x.lot.brand === r.lot.brand && (x.month || !x.noMonth))
/** The cars of one model share a docket: give the one just chosen to the other cars that have none. */
async function useForOthers(r: any) {
  const todo = needDocket(r); let done = 0
  for (const x of todo) { try { await chooseDocket(x, r.docket, true); done++ } catch { /* that car stays as it was */ } }
  r.note = done + ' other car' + (done === 1 ? '' : 's') + ' now use this docket.' + (done < todo.length ? ' ' + (todo.length - done) + ' could not be worked out.' : ''); r.noteOk = true
}
const photo = (r: any) => (Array.isArray(r.lot.photos) ? r.lot.photos[0] : null)
const LOTCOLS = 'id,brand,model,model_code,grade,color,mfg_year,mfg_month,first_reg_month,mileage_km,venue,start_price_jpy,photos,bid_deadline,lot_no,engine_cc,transmission,fuel,drive,sheet_url'
/** The bidding cars that match, each with its price: the recommended bid, else the usual winning price, else the starting price. */
async function findBidding(rate: number, refData: any): Promise<any[]> {
  let query = db.from('lots').select(LOTCOLS, { count: 'exact' }).gt('bid_deadline', new Date().toISOString()).eq('my_eligible', true)
  if (brand.value) query = query.eq('brand', brand.value)
  if (brand.value && model.value) query = query.eq(bo.modelColumn('bidding'), model.value)
  for (const w of searchWords(q.value)) query = query.or(['model', 'brand', 'model_code', 'chassis_no'].map((c) => `${c}.ilike.%${w}%`).join(','))
  if (yearFrom.value) query = query.gte('mfg_year', yearFrom.value)
  if (yearTo.value) query = query.lte('mfg_year', yearTo.value)
  if (maxRm.value && rate > 0) query = query.lte('start_price_jpy', Math.round(maxRm.value / rate))
  const { data, error, count } = await query.order('bid_deadline').order('id').range(0, MAXCARS - 1)
  if (error) throw error
  const lots: any[] = data || []
  total.value += count || 0
  const rec = new Map<string, number>(), duty = new Map<string, number>()
  for (let i = 0; i < lots.length; i += 60) {
    const { data: d } = await db.rpc('lite_card_prices', { p_ids: lots.slice(i, i + 60).map((l) => l.id) })
    for (const x of d || []) if (x.price_jpy > 0) rec.set(x.id, Number(x.price_jpy))
  }
  for (let i = 0; i < lots.length; i += 100) {
    const { data: d } = await db.from('lot_costs').select('lot_id,duty_myr').in('lot_id', lots.slice(i, i + 100).map((l) => l.id))
    for (const x of d || []) if (x.duty_myr != null) duty.set(x.lot_id, Number(x.duty_myr))
  }
  const hist = new Map<string, any>(lots.map((l) => [l.id, { brand: l.brand, model: l.model, mfg_year: l.mfg_year, model_code: l.model_code, mileage_km: l.mileage_km, color: l.color, grade: l.grade, history: null as any }]))
  await board.loadHistory(lots.filter((l) => !rec.has(l.id) && l.mfg_year).map((l) => hist.get(l.id)))
  const dec = new Map<string, string>()      // the docket already chosen for a car
  for (let i = 0; i < lots.length; i += 100) {
    const { data: d } = await db.from('lot_docket_decisions').select('lot_id,docket_id').in('lot_id', lots.slice(i, i + 100).map((l) => l.id))
    for (const x of d || []) if (x.docket_id) dec.set(x.lot_id, x.docket_id)
  }
  return lots.map((lot) => {
    const start = lot.start_price_jpy > 0 ? Number(lot.start_price_jpy) : null
    const rc = rec.get(lot.id) || null, hs = hist.get(lot.id)?.history?.price || null
    const month = Number(lot.mfg_month || lot.first_reg_month) || 0
    const r = reactive<any>({ key: lot.id, op: false, title: `${lot.brand} ${lot.model}`, lot, body: rc || hs || start, p: null, duty: duty.get(lot.id) ?? null, why: '', startOnly: !rc && !hs && !!start, on: false, own: null as number | null,
      docket: refData.dockets.find((x: any) => x.id === dec.get(lot.id)) || null, month, noMonth: !month, pickOpen: false, search: '', busy: false, note: '', noteOk: false })
    reprice(r); r.on = r.p.importMyr != null
    return r
  })
}
/** The One price cars that match: the fixed price is the body price; the docket comes with the car, or is the one docket that fits. */
async function findOnePrice(rate: number, refData: any): Promise<any[]> {
  let query = openOffers(db.from('one_price_lots').select('*', { count: 'exact' }))
  if (brand.value) query = query.eq('brand', brand.value)
  if (brand.value && model.value) query = query.eq(po.modelColumn('one_price'), model.value)
  for (const w of searchWords(q.value)) query = query.or(['model', 'brand', 'grade', 'model_code', 'chassis_no'].map((c) => `${c}.ilike.%${w}%`).join(','))
  if (yearFrom.value) query = query.gte('mfg_year', yearFrom.value)
  if (yearTo.value) query = query.lte('mfg_year', yearTo.value)
  if (maxRm.value && rate > 0) query = query.lte('price_jpy', Math.round(maxRm.value / rate))
  const { data, error, count } = await query.order('deadline', { ascending: true, nullsFirst: false }).order('id').range(0, MAXCARS - 1)
  if (error) throw error
  total.value += count || 0
  return Promise.all((data || []).map(async (o: any) => {
    const lot = { ...o, trim: o.grade, grade: o.auction_grade, bid_deadline: o.deadline, lot_no: null }
    const month = Number(o.mfg_month || o.first_reg_month) || 0
    const r = reactive<any>({ key: o.id, op: true, title: [o.brand, o.model, o.grade].filter(Boolean).join(' '), lot, body: Number(o.price_jpy) > 0 ? Number(o.price_jpy) : null, p: null, duty: null, why: '', startOnly: false, on: false, own: null as number | null,
      docket: null, month, noMonth: !month, pickOpen: false, search: '', busy: false, note: '', noteOk: false })
    const own = o.docket_id ? refData.dockets.find((d: any) => d.id === o.docket_id) : null
    const pool = own ? [own] : docketPool(refData.dockets, lot).pool
    if (pool.length === 1) {
      r.docket = pool[0]
      if (month) { try { const t = await dk.trial(pool[0], lot); if (t.cost) r.duty = t.cost.duty_myr } catch { /* the docket can be chosen on the row */ } }
    }
    reprice(r); r.on = r.p.importMyr != null
    return r
  }))
}
async function search() {
  searching.value = true; searched.value = true; err.value = ''; made.value = null; total.value = 0
  try {
    await board.loadFees()
    const rate = board.rate.value, refData = await refs.load()
    const [bid, op] = await Promise.all([kindSel.value === 'one_price' ? [] : findBidding(rate, refData), kindSel.value === 'bidding' ? [] : findOnePrice(rate, refData)])
    rows.value = [...bid, ...op].filter((r) => !onLink.value.has(r.key))
  } catch (e: any) { err.value = e.message; rows.value = [] } finally { searching.value = false }
}

// ── Step 3: the margin ──
// "on Import Price", as in the CarzNexus recon calculator: a % of the import price (rounded to RM 10), or a fixed RM amount. A car's own box beats both.
const mode = ref<'pct' | 'amt'>('pct'), pct = ref<number | null>(3), amt = ref<number | null>(8000)
const ok = (r: any) => r.p.importMyr != null
const defMargin = (r: any) => (mode.value === 'pct' ? Math.round((Number(r.p.importMyr) * Number(pct.value || 0)) / 100 / 10) * 10 : Math.round(Number(amt.value || 0)))
const marginOf = (r: any) => (r.own != null ? Math.round(r.own) : defMargin(r))
/** What the customer sees: three lines that add up to the total. Our margin is inside the Car price. */
function shown(r: any) {
  const f2 = board.fees.value
  const car = Math.round(r.p.bodyMyr) + Math.round(r.p.agentMyr) + marginOf(r), dutyL = Math.round(r.duty), fees = Math.round(f2.portMyr + f2.inlandMyr + f2.apFeeMyr)
  return { car, duty: dutyL, fees, total: car + dutyL + fees }
}
const pubRows = computed(() => rows.value.filter((r) => r.on && ok(r)))
const nopr = computed(() => rows.value.filter((r) => !ok(r)).length)
const tick = (v: boolean) => { for (const r of rows.value) r.on = v && ok(r) }

// ── the link ──
const made = ref<any>(null), links = ref<any[]>([]), copiedUrl = ref('')
const linkBase = () => (/^(localhost|127\.0\.0\.1)$/.test(location.hostname) ? location.origin : outsiderUrl())
const urlOf = (p: any) => `${linkBase()}/w/${p.token}`
function carRow(r: any) {
  const s = shown(r)
  return { lot_id: r.lot.id, kind: r.op ? 'one_price' : 'bid', title: r.title, year: r.lot.mfg_year, km: r.lot.mileage_km, grade: r.lot.grade, venue: r.lot.venue, car_myr: s.car, duty_myr: s.duty, fees_myr: s.fees, total_myr: s.total, margin_myr: marginOf(r) }
}
async function create() {
  busy.value = true; err.value = ''; made.value = null
  try {
    const cars = pubRows.value.map(carRow)
    const label = [brand.value, model.value || q.value].filter(Boolean).join(' ') || 'cars'
    const { data, error } = await db.rpc('walkin_publish', { p_label: f.label.trim(), p_phone: f.phone, p_whatsapp: f.wa, p_hours: f.hours, p_model: label, p_mode: mode.value, p_value: mode.value === 'pct' ? Number(pct.value || 0) : Number(amt.value || 0), p_rows: cars })
    if (error) throw error
    made.value = { label: f.label.trim(), phone: f.phone, hours: f.hours, cars: data.cars, url: `${linkBase()}/w/${data.token}` }
    try { localStorage.setItem('walkin-wa', f.wa) } catch { /* private mode */ }
    await loadLinks()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
const waCustomer = (m: any) => `https://wa.me/${digits(m.phone)}?text=${encodeURIComponent(`Hi ${m.label}, here are the cars we talked about, with their prices:\n${m.url}\nThe page is open for ${m.hours} hours. Tell me which one you like.`)}`
async function copy(url: string) { try { await navigator.clipboard.writeText(url); copiedUrl.value = url; setTimeout(() => { if (copiedUrl.value === url) copiedUrl.value = '' }, 2000) } catch { err.value = 'Could not copy. Select the link and copy by hand.' } }
async function loadLinks() {
  const { data, error } = await db.rpc('walkin_links_list')      // your own links; admin sees everyone's, with who made each
  if (error) throw error
  links.value = data || []
}
// ── edit a link that is already shared: add cars from a new search, take cars off ──
const editing = ref<any>(null), editCars = ref<any[]>([]), gone = ref(new Set<string>())
const onLink = computed(() => new Set(editCars.value.map((c) => c.car_key)))
function toggleGone(k: string) { const g = new Set(gone.value); if (g.has(k)) g.delete(k); else g.add(k); gone.value = g }
async function startEdit(p: any) {
  err.value = ''; made.value = null
  const { data, error } = await db.from('walkin_cars').select('car_key,one_price_id,snap,margin_myr,sort').eq('link_id', p.id).order('sort')
  if (error) { err.value = error.message; return }
  editing.value = p; editCars.value = data || []; gone.value = new Set(); rows.value = []; searched.value = false
  window.scrollTo({ top: 0, behavior: 'smooth' })
}
function stopEdit() { editing.value = null; editCars.value = []; gone.value = new Set(); rows.value = []; searched.value = false }
async function saveEdit() {
  if (!editing.value) return
  busy.value = true; err.value = ''
  try {
    const { data, error } = await db.rpc('walkin_update', { p_id: editing.value.id, p_add: pubRows.value.map(carRow), p_remove: [...gone.value] })
    if (error) throw error
    made.value = { label: editing.value.label, phone: editing.value.phone, hours: editing.value.hours, cars: data.cars, url: urlOf(editing.value), edited: true }
    stopEdit(); await loadLinks()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
const isEnded = (p: any) => new Date(p.expires_at).getTime() <= now.value
const endsIn = (p: any) => timeLeft(p.expires_at, now.value).label
async function extend(p: any, h: number) {
  busy.value = true; err.value = ''
  try { const { error } = await db.rpc('walkin_link_expiry', { p_id: p.id, p_hours: h }); if (error) throw error; await loadLinks() } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function endNow(p: any) {
  if (!await askYes(`End ${p.label}'s link now? They will see "this link has ended".`, { title: 'End the link', ok: 'End now', danger: true })) return
  busy.value = true; err.value = ''
  try { const { error } = await db.rpc('walkin_link_expiry', { p_id: p.id, p_hours: 0 }); if (error) throw error; await loadLinks() } catch (e: any) { err.value = e.message } finally { busy.value = false }
}

onMounted(async () => {
  try { f.wa = localStorage.getItem('walkin-wa') || '' } catch { /* private mode */ }
  loadBrands().catch(listError)
  try {
    await loadLinks()
    if (!f.wa) { const r = await db.rpc('promo_link_get'); if (r.data?.whatsapp) f.wa = r.data.whatsapp }      // the number typed on the Recommend list
  } catch (e: any) { err.value = e.message } finally { loading.value = false }
})
</script>

<style scoped>
.sect { margin-bottom: 16px; }
.editbox { border-color: var(--ac); }
.sect h2 { margin: 0 0 12px; font-size: 16px; }
.g4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; align-items: end; }
.f input, .f select, .filters input, .filters select, .filters .btn, .col input { height: 40px; box-sizing: border-box; }
.filters .btn { display: inline-flex; align-items: center; justify-content: center; }
.filters :deep(input) { height: 40px; box-sizing: border-box; }
.f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; align-content: end; } .f input, .f select { width: 100%; }
.filters { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 10px; align-items: center; }
.filters > * { order: 3; min-width: 0; } .filters .wide { grid-column: span 2; }
.sbox { position: relative; grid-column: span 3; order: 1 !important; }
.filters .kindsel { grid-column: span 2; order: 1; }
.filters .sbtn { order: 2; width: 100%; } .sbox input { width: 100%; box-sizing: border-box; padding-right: 36px; }
.clr { position: absolute; right: 6px; top: 50%; transform: translateY(-50%); width: 26px; height: 26px; border-radius: 50%; border: 0; background: transparent; color: var(--mu); display: grid; place-items: center; cursor: pointer; padding: 0; }
.clr:hover, .clr:focus-visible { color: var(--ac); background: color-mix(in srgb, var(--ac) 14%, transparent); }
.clr svg { width: 12px; height: 12px; }
.cur { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.cur button { height: 38px; padding: 0 14px; background: transparent; color: var(--mu); border: 0; font-weight: 600; cursor: pointer; }
.cur button.on { background: var(--ac); color: var(--onac, #1a0b05); }
.mnote { flex: 1 1 260px; max-width: 520px; line-height: 1.45; }
.list { display: grid; gap: 8px; }
.cr { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border: 1px solid var(--line); border-radius: 12px; background: var(--s1); flex-wrap: wrap; }
.cr.off .mid, .cr.off .nums, .cr.off .th { opacity: .6; }
.dkb { flex: 1 1 100%; border-top: 1px solid var(--line); padding-top: 10px; display: grid; gap: 8px; }
.dkl { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; min-width: 0; } .dkl b { font-size: 13.5px; overflow-wrap: anywhere; }
.kb { display: inline-block; font-size: 11px; font-weight: 700; letter-spacing: .3px; padding: 2px 9px; border-radius: 999px; border: 1px solid var(--line); color: var(--mu); margin-right: 4px; vertical-align: 1px; } .kb.op { background: var(--ac); border-color: var(--ac); color: var(--onac, #1a0b05); }
.sp { display: flex; flex-wrap: wrap; gap: 4px 12px; margin-top: 4px; font-size: 12.5px; } .sp small { color: var(--mu); font-size: 11px; } .sp b { color: var(--tx); }
.sht { position: relative; border: 1px solid var(--line); padding: 0; cursor: pointer; background: #fff; } .sht img { object-fit: cover; object-position: top; } .sht span { position: absolute; left: 0; right: 0; bottom: 0; background: rgba(0, 0, 0, .7); color: #fff; font-size: 10.5px; padding: 2px 0; text-align: center; } .sht:hover { border-color: var(--ac); }
.sv { position: fixed; inset: 0; z-index: 3000; background: rgba(0, 0, 0, .92); display: flex; flex-direction: column; }
.svx { align-self: flex-end; margin: 12px 14px 4px; width: 40px; height: 40px; border-radius: 50%; border: 0; background: rgba(255, 255, 255, .15); color: #fff; font-size: 18px; cursor: pointer; flex: none; }
.svbox { flex: 1; overflow: auto; padding: 0 12px 16px; display: flex; justify-content: center; } .svbox img { width: min(1100px, 100%); height: auto; align-self: flex-start; background: #fff; border-radius: 6px; }
.mrow { display: inline-flex; align-items: center; gap: 6px; }
.panel { display: grid; gap: 6px; max-height: 260px; overflow: auto; }
.opt { display: flex; justify-content: space-between; align-items: center; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; min-height: 44px; cursor: pointer; text-align: left; color: inherit; } .opt:hover { border-color: var(--ac); } .opt b { font-size: 13.5px; overflow-wrap: anywhere; }
.warnbox { background: rgba(255, 170, 0, .12); border: 1px solid rgba(255, 170, 0, .4); border-radius: 8px; padding: 8px 10px; font-size: 13px; }
.ck { width: 20px; height: 20px; flex: none; accent-color: var(--ac); }
.th { width: 88px; height: 60px; border-radius: 8px; background: var(--s2); overflow: hidden; display: grid; place-items: center; flex: none; }
.th img { width: 100%; height: 100%; object-fit: cover; }
.mid { flex: 1 1 200px; min-width: 0; }
.nums { flex: 1 1 400px; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; align-items: end; } .mid b { overflow-wrap: anywhere; }
.col { display: grid; gap: 3px; font-size: 12px; color: var(--mu); min-width: 0; } .col.r { text-align: right; } .col b { font-size: 15px; color: var(--tx); } .col b.ac { color: var(--ac); font-size: 16px; }
.col input { height: 34px; width: 100%; box-sizing: border-box; }
.warn { color: var(--warn, #ffb347); }
.lnk { text-decoration: none; display: inline-flex; align-items: center; }
.down { color: var(--bad); }
@media (max-width: 900px) { .g4 { grid-template-columns: 1fr 1fr; } }
@media (max-width: 640px) { .filters { grid-template-columns: 1fr 1fr; } .filters .wide { grid-column: span 1; } .filters .maxp { grid-column: span 2; } .sbox { grid-column: span 2; } .filters .kindsel { grid-column: span 2; } .filters .sbtn { order: 9; grid-column: span 2; } }
@media (max-width: 640px) { .g4 { grid-template-columns: 1fr; } .col.r { text-align: left; } .nums { flex-basis: 100%; gap: 8px; } .col b { font-size: 14px; } .col b.ac { font-size: 14px; } }
</style>
