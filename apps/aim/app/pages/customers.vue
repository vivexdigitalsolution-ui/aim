
<template>
  <div>
    <h1>Walk-in customers</h1>
    <p class="sub">Could not close the customer in the shop? Pick the one model they want, set your margin, and send them a link. No login. They browse the open cars of that model on their own phone and see one import price per car. When they like one, they tap WhatsApp to you. When the time is up the link stops working and shows a polite screen with your WhatsApp.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>

    <div class="card sect">
      <h2><span class="ac">Step 1</span> Customer</h2>
      <div class="g4">
        <label class="f">Name *<input v-model="f.label" placeholder="Mr Tan" maxlength="120" /></label>
        <label class="f">Customer WhatsApp number<input v-model="f.phone" inputmode="tel" placeholder="60123456789" maxlength="24" /></label>
        <label class="f">Link works for (then it ends)
          <div class="row wrap" style="gap: 6px; justify-content: flex-start">
            <input v-model.number="f.hours" type="number" min="1" max="720" style="width: 80px" aria-label="Hours the link works" />
            <span v-for="h in [6, 24, 48, 72]" :key="h" class="chip tag" :class="{ on: f.hours === h }" @click="f.hours = h">{{ h }} h</span>
          </div>
        </label>
        <label class="f">Our WhatsApp number * (the buttons go here)<input v-model="f.wa" inputmode="tel" placeholder="60123456789" :aria-invalid="!waOk" /></label>
      </div>
    </div>

    <div class="card sect">
      <h2><span class="ac">Step 2</span> Pick the one model he wants</h2>
      <p class="muted small" style="margin: 0 0 10px">Same search and filters as the Cars page (bidding cars). The matching open cars come up below.</p>
      <div class="filters">
        <div class="sbox"><input v-model="q" placeholder="Search make or model" @keyup.enter="search" /><button v-if="q" class="clr" type="button" aria-label="Clear the search" title="Clear" @click="clearQ"><svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" /></svg></button></div>
        <select v-model="brand" aria-label="Make" @change="brandChanged"><option value="">All makes</option><option v-for="b in brandOptions" :key="b" :value="b">{{ b }}</option></select>
        <select v-model="model" aria-label="Model" :disabled="!brand" :title="brand ? '' : 'Choose a make first'" @change="search"><option value="">{{ !brand ? 'Select a make first' : modelsLoading ? 'Loading models ...' : 'All models' }}</option><option v-for="m in modelOptions" :key="m" :value="m">{{ m }}</option></select>
        <select v-model.number="yearFrom" aria-label="Year from" @change="search"><option :value="0">Year from</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
        <select v-model.number="yearTo" aria-label="Year to" @change="search"><option :value="0">Year to</option><option v-for="y in years" :key="y" :value="y">{{ y }}</option></select>
        <NumInput v-model="maxRm" placeholder="Max price RM" style="width: 150px" @keyup.enter="search" />
        <button class="btn" :disabled="searching" @click="search">Search</button>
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
          <input v-model="r.on" type="checkbox" class="ck" :disabled="!ok(r)" :aria-label="'Show ' + r.lot.brand + ' ' + r.lot.model" />
          <div class="th shield"><img v-if="photo(r)" :src="photo(r)" loading="lazy" alt="" /><span v-else class="muted small">photo</span></div>
          <div class="mid">
            <b>{{ r.lot.brand }} {{ r.lot.model }}</b>
            <div class="muted small">{{ [r.lot.mfg_year, r.lot.mileage_km != null ? r.lot.mileage_km.toLocaleString('en-US') + ' km' : null, r.lot.grade ? 'Grade ' + r.lot.grade : null, r.lot.venue].filter(Boolean).join(' · ') }}</div>
            <div v-if="!ok(r)" class="muted small warn">No price yet: {{ r.why }}</div>
            <div v-else-if="r.startOnly" class="muted small warn">Starting price only: no comparable sales. Check it.</div>
          </div>
          <template v-if="ok(r)">
            <div class="col r">Our import price<b>RM {{ myr(r.p.importMyr) }}</b></div>
            <div class="col"><span class="muted small">Margin RM</span><NumInput v-model="r.own" :placeholder="myr(defMargin(r))" :aria-label="'Margin for ' + r.lot.model" /></div>
            <div class="col r">Customer sees<b class="ac">RM {{ myr(shown(r).total) }}</b></div>
          </template>
        </div>
      </div>

      <div class="row wrap" style="gap: 12px; margin-top: 16px; justify-content: flex-start">
        <button class="btn" :disabled="busy || !pubRows.length || !f.label.trim() || !waOk" @click="create">Create link for {{ pubRows.length }} {{ pubRows.length === 1 ? 'car' : 'cars' }}</button>
        <span class="muted small">{{ !f.label.trim() ? 'Type the customer\'s name in step 1.' : !waOk ? 'Type our WhatsApp number in step 1.' : 'Then copy the link, or send it on WhatsApp.' }}</span>
      </div>
      <div v-if="made" class="okmsg" style="margin-top: 14px">
        <b>Link ready for {{ made.label }}: {{ made.cars }} car(s), works for {{ made.hours }} hours.</b>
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
            <div class="muted small">{{ p.model || 'cars' }} · {{ p.walkin_cars?.[0]?.count ?? 0 }} cars · margin {{ p.margin_mode === 'pct' ? p.margin_value + '%' : 'RM ' + myr(p.margin_value) }} · made {{ fmtMytDateTime(p.created_at) }}</div>
            <div class="muted small">Opened {{ p.opens }} time{{ p.opens === 1 ? '' : 's' }}<template v-if="p.last_opened_at"> · last {{ fmtMytDateTime(p.last_opened_at) }}</template></div>
          </div>
          <span class="chip" :class="isEnded(p) ? '' : 'ok'">{{ isEnded(p) ? 'ended' : 'ends in ' + endsIn(p) }}</span>
        </div>
        <div class="row wrap" style="gap: 8px; margin-top: 10px; justify-content: flex-start">
          <button class="btn ghost sm" @click="copy(urlOf(p))">{{ copiedUrl === urlOf(p) ? 'Copied' : 'Copy link' }}</button>
          <a v-if="digits(p.phone)" :href="waCustomer({ ...p, url: urlOf(p), hours: p.hours })" target="_blank" rel="noopener" class="btn ghost sm lnk">Send on WhatsApp</a>
          <button class="btn ghost sm" :disabled="busy" @click="extend(p, 24)">+24 h</button>
          <button v-if="!isEnded(p)" class="btn ghost sm down" :disabled="busy" @click="endNow(p)">End now</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { offerPricing, fmtMytDateTime, timeLeft } from '@aim/core'

const db = useDb()
const board = useMarginBoard()
const now = useNow()
const f = reactive({ label: '', phone: '', hours: 48, wa: '' })
const waOk = computed(() => f.wa.replace(/[^0-9]/g, '').length >= 8)
const digits = (s: string) => String(s || '').replace(/[^0-9]/g, '')
const err = ref(''), busy = ref(false), loading = ref(true), searching = ref(false), searched = ref(false)
const myr = (n: number | null | undefined) => (n == null ? '–' : Math.round(Number(n)).toLocaleString('en-US'))

// ── Step 2: the same search and filters as the Cars page (bidding cars) ──
const q = ref(''), brand = ref(''), model = ref(''), yearFrom = ref(0), yearTo = ref(0), maxRm = ref<number | null>(null)
const years = Array.from({ length: 12 }, (_, i) => new Date().getFullYear() - i)
const { brands, models, modelsLoading, modelColumn, loadBrands, loadModels } = useCarFilterOptions()
const brandOptions = computed(() => (brand.value && !brands.value.includes(brand.value) ? [brand.value, ...brands.value] : brands.value))
const modelOptions = computed(() => (model.value && !models.value.includes(model.value) ? [model.value, ...models.value] : models.value))
const listError = (e: any) => { err.value = 'The make and model lists could not be loaded: ' + e.message }
async function brandChanged() { model.value = ''; loadModels('bidding', brand.value).catch(listError); await search() }
function clearQ() { q.value = ''; search() }
/** Every word typed must be found in the make, model or chassis code (FL5 finds a Civic Type R). A letter on its own belongs to the word before it. */
function searchWords(raw: string): string[] {
  const out: string[] = []
  for (const w of raw.replace(/[,()%*\\"]/g, ' ').split(/\s+/).filter(Boolean)) { if (w.length === 1 && out.length) out[out.length - 1] += ' ' + w; else out.push(w) }
  return out
}

const rows = ref<any[]>([]), total = ref(0)
const MAXCARS = 300
const photo = (r: any) => (Array.isArray(r.lot.photos) ? r.lot.photos[0] : null)
async function search() {
  searching.value = true; searched.value = true; err.value = ''; made.value = null
  try {
    await board.loadFees()
    const rate = board.rate.value
    let query = db.from('lots').select('id,brand,model,model_code,grade,color,mfg_year,mfg_month,first_reg_month,mileage_km,venue,start_price_jpy,photos,bid_deadline,lot_no', { count: 'exact' }).gt('bid_deadline', new Date().toISOString()).eq('my_eligible', true)
    if (brand.value) query = query.eq('brand', brand.value)
    if (brand.value && model.value) query = query.eq(modelColumn('bidding'), model.value)
    for (const w of searchWords(q.value)) query = query.or(['model', 'brand', 'model_code', 'chassis_no'].map((c) => `${c}.ilike.%${w}%`).join(','))
    if (yearFrom.value) query = query.gte('mfg_year', yearFrom.value)
    if (yearTo.value) query = query.lte('mfg_year', yearTo.value)
    if (maxRm.value && rate > 0) query = query.lte('start_price_jpy', Math.round(maxRm.value / rate))
    const { data, error, count } = await query.order('bid_deadline').order('id').range(0, MAXCARS - 1)
    if (error) throw error
    const lots: any[] = data || []
    total.value = count || 0
    // the price of each car, the way the Recommend list works it out: the recommended bid, else the usual winning price, else the starting price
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
    const fees = board.fees.value
    rows.value = lots.map((lot) => {
      const start = lot.start_price_jpy > 0 ? Number(lot.start_price_jpy) : null
      const rc = rec.get(lot.id) || null, hs = hist.get(lot.id)?.history?.price || null, body = rc || hs || start
      const d = duty.get(lot.id) ?? null
      const p = offerPricing({ historyJpy: body, rate, dutyMyr: d, portMyr: fees.portMyr, inlandMyr: fees.inlandMyr, apFeeMyr: fees.apFeeMyr, onePrice: false })
      const why = !body ? 'no usual winning price or starting price' : d == null ? 'no docket for this car yet (open it on the Cars page and choose one)' : 'no exchange rate'
      return reactive({ key: lot.id, lot, p, duty: d, why, startOnly: !rc && !hs && !!start, on: p.importMyr != null, own: null as number | null })
    })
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
async function create() {
  busy.value = true; err.value = ''; made.value = null
  try {
    const cars = pubRows.value.map((r) => {
      const s = shown(r)
      return { lot_id: r.lot.id, title: `${r.lot.brand} ${r.lot.model}`, year: r.lot.mfg_year, km: r.lot.mileage_km, grade: r.lot.grade, venue: r.lot.venue, car_myr: s.car, duty_myr: s.duty, fees_myr: s.fees, total_myr: s.total, margin_myr: marginOf(r) }
    })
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
  const { data, error } = await db.from('walkin_links').select('*, walkin_cars(count)').order('created_at', { ascending: false }).limit(60)
  if (error) throw error
  links.value = data || []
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
  loadBrands('bidding').catch(listError)
  try {
    await loadLinks()
    if (!f.wa) { const r = await db.rpc('promo_link_get'); if (r.data?.whatsapp) f.wa = r.data.whatsapp }      // the number typed on the Recommend list
  } catch (e: any) { err.value = e.message } finally { loading.value = false }
})
</script>

<style scoped>
.sect { margin-bottom: 16px; }
.sect h2 { margin: 0 0 12px; font-size: 16px; }
.g4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; }
.f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; align-content: start; } .f input { width: 100%; box-sizing: border-box; }
.filters { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
.sbox { position: relative; flex: 1 1 220px; min-width: 160px; } .sbox input { width: 100%; box-sizing: border-box; padding-right: 36px; }
.clr { position: absolute; right: 6px; top: 50%; transform: translateY(-50%); width: 26px; height: 26px; border-radius: 50%; border: 0; background: transparent; color: var(--mu); display: grid; place-items: center; cursor: pointer; padding: 0; }
.clr:hover, .clr:focus-visible { color: var(--ac); background: color-mix(in srgb, var(--ac) 14%, transparent); }
.clr svg { width: 12px; height: 12px; }
.cur { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.cur button { height: 38px; padding: 0 14px; background: transparent; color: var(--mu); border: 0; font-weight: 600; cursor: pointer; }
.cur button.on { background: var(--ac); color: var(--onac, #1a0b05); }
.mnote { flex: 1 1 260px; max-width: 520px; line-height: 1.45; }
.list { display: grid; gap: 8px; }
.cr { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border: 1px solid var(--line); border-radius: 12px; background: var(--s1); flex-wrap: wrap; }
.cr.off { opacity: .6; }
.ck { width: 20px; height: 20px; flex: none; accent-color: var(--ac); }
.th { width: 88px; height: 60px; border-radius: 8px; background: var(--s2); overflow: hidden; display: grid; place-items: center; flex: none; }
.th img { width: 100%; height: 100%; object-fit: cover; }
.mid { flex: 1 1 220px; min-width: 0; } .mid b { overflow-wrap: anywhere; }
.col { display: grid; gap: 3px; font-size: 12px; color: var(--mu); width: 130px; } .col.r { text-align: right; } .col b { font-size: 15px; color: var(--tx); } .col b.ac { color: var(--ac); font-size: 16px; }
.col input { height: 34px; width: 100%; box-sizing: border-box; }
.warn { color: var(--warn, #ffb347); }
.lnk { text-decoration: none; display: inline-flex; align-items: center; }
.down { color: var(--bad); }
@media (max-width: 900px) { .g4 { grid-template-columns: 1fr 1fr; } }
@media (max-width: 640px) { .g4 { grid-template-columns: 1fr; } .col { width: auto; flex: 1 1 100px; } .col.r { text-align: left; } }
</style>
