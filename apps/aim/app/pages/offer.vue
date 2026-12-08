<template>
  <div>
    <h1>Offer report</h1>
    <p class="sub">The cars you picked with <b>＋ Recommend</b> on the Cars page. Send this list to AP holders who are not our customers yet: each car shows the body price, agent fee and shipping, and the import price. They add their own margin.</p>

    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted">Loading ...</div>
    <div v-else-if="!rows.length" class="card muted">No car picked yet. Open <NuxtLink to="/cars" class="ac">Cars</NuxtLink> and press <b>＋ Recommend</b> on the cars you want to offer.</div>

    <template v-else>
      <div class="card row wrap tbar">
        <label class="f" style="margin: 0">Offer title<input v-model="title" class="ttl" /></label>
        <button class="btn" @click="copyText">{{ copied ? 'Copied' : 'Copy as message' }}</button>
        <button class="btn ghost" :disabled="busy" @click="printPage">Print / save as PDF</button>
        <button class="btn ghost" :disabled="busy" @click="saveBatch">Save this offer</button>
        <button class="btn ghost" :disabled="busy" @click="clearAll">Clear the list</button>
        <span class="muted small rnote">¥1 = RM {{ board.rate.value }} · port RM {{ board.fees.value.portMyr }} + inland RM {{ board.fees.value.inlandMyr }} + AP fee RM {{ board.fees.value.apFeeMyr }}</span>
      </div>

      <div class="card" style="margin-bottom: 14px">
        <h2>Show these cars to AP holders without a login</h2>
        <p class="muted small" style="margin: 4px 0 10px">Publish puts the cars above on one web page (photos, details and the import price, no auction sheet). Send the link by WhatsApp or email. Each car has buttons to ask us a question, or to say they want to bid or buy: it comes to <NuxtLink to="/offer/leads" class="ac">AP leads</NuxtLink> for you to follow up. Publish again whenever you change the list.</p>
        <div class="row wrap pubrow" style="gap: 10px; justify-content: flex-start">
          <label class="f" style="margin: 0; flex: 1 1 280px">Words at the top of the page<input v-model="intro" maxlength="600" placeholder="Japan auction cars picked for you. Tell us which one you like." /></label>
          <label class="f" style="margin: 0">Our WhatsApp number (needed)<input v-model="wa" inputmode="tel" placeholder="60123456789" style="width: 190px" :aria-invalid="!waOk" /></label>
          <button class="btn" :disabled="busy || !waOk || !rows.some((r) => r.p.importMyr != null && !r.preview)" :title="waOk ? '' : 'Type our WhatsApp number first'" @click="publish">Publish {{ pubCount }} {{ pubCount === 1 ? 'car' : 'cars' }}</button>
        </div>
        <div v-if="!waOk" class="muted small" style="margin-top: 6px">Type our WhatsApp number (with the country code, for example 60123456789) to publish: it is the number customers reach us on.</div>
        <div v-if="link" class="row wrap linkrow" style="gap: 8px; margin-top: 12px; justify-content: flex-start; align-items: center">
          <input :value="link" readonly style="flex: 1 1 320px; min-width: 0" @focus="($event.target as HTMLInputElement).select()" />
          <button class="btn ghost sm lbtn" @click="copyLink">{{ linkCopied ? 'Copied' : 'Copy link' }}</button>
          <a :href="link" target="_blank" rel="noopener" class="btn ghost sm lbtn">Open</a>
          <button class="btn ghost sm lbtn" :disabled="busy" @click="newLink">New link</button>
        </div>
        <div v-if="published" class="muted small" style="margin-top: 6px">Last published {{ fmtMytDateTime(published) }} MYT. {{ liveCars }} car(s) still open for bidding on the page. Prices on the page are the ones at that time.</div>
      </div>

      <div class="grid offer">
        <div v-for="r in rows" :key="r.lot.id" class="card car">
          <div class="ph"><PhotoCarousel :photos="r.lot.photos" :sheet="r.lot.sheet_url" /></div>
          <div class="body">
            <div class="row"><b>{{ r.lot.brand }} {{ r.lot.model }}</b><button class="btn ghost sm noprint" title="Take off the list" @click="remove(r.lot.id)">✕</button></div>
            <div class="muted small">{{ [r.lot.mfg_year, r.lot.mileage_km != null ? r.lot.mileage_km.toLocaleString('en-US') + ' km' : null, r.lot.grade ? 'Grade ' + r.lot.grade : null, r.lot.venue].filter(Boolean).join(' · ') }}</div>
            <table v-if="r.p.importMyr != null" class="spec top">
              <tr><td>Body price</td><td class="r">RM {{ myr(r.p.bodyMyr) }}</td></tr>
              <tr><td>Agent fee &amp; shipping</td><td class="r">RM {{ myr(r.p.agentMyr) }}</td></tr>
              <tr class="sum"><td><b>Import price</b></td><td class="r"><b>RM {{ myr(r.p.importMyr) }}</b></td></tr>
            </table>
            <div v-else class="warnbox">No price yet: {{ r.why }}</div>
            <div class="muted small" style="margin-top: 4px">{{ r.basis }}</div>
            <div v-if="r.startOnly && r.p.importMyr != null" class="warnbox" style="margin-top: 6px">Starting price only. Check it before you send this car out.</div>

            <details v-if="r.p.importMyr != null" class="bkd noprint" :open="r.showBk" @toggle="r.showBk = ($event.target as HTMLDetailsElement).open">
              <summary>Price breakdown</summary>
              <table class="spec">
                <tr><td>Car price<span class="yn">¥{{ myr(r.p.bodyJpy) }}</span></td><td class="r">RM {{ myr(r.p.bodyMyr) }}</td></tr>
                <tr><td>Agent fee &amp; shipping<span class="yn">¥{{ myr(r.p.agentJpy) }}</span></td><td class="r">RM {{ myr(r.p.agentMyr) }}</td></tr>
                <tr><td>Customs duty<span v-if="r.docket" class="yn">{{ r.docket.model }}</span></td><td class="r">RM {{ myr(r.duty) }}</td></tr>
                <tr><td>Port clearance</td><td class="r">RM {{ myr(board.fees.value.portMyr) }}</td></tr>
                <tr><td>Inland transfer</td><td class="r">RM {{ myr(board.fees.value.inlandMyr) }}</td></tr>
                <tr><td>AP fee</td><td class="r">RM {{ myr(board.fees.value.apFeeMyr) }}</td></tr>
                <tr class="sum"><td><b>Import price</b></td><td class="r"><b>RM {{ myr(r.p.importMyr) }}</b></td></tr>
              </table>
              <div class="muted small">At ¥1 = RM {{ board.rate.value }}. The same figures as the car page.</div>
            </details>

            <div class="dkb noprint">
              <div class="dkl">
                <span class="muted small">Docket</span>
                <b>{{ r.docket ? r.docket.model : 'none yet' }}</b>
                <span v-if="r.preview" class="chip warn">Not saved yet</span>
              </div>
              <div class="dka">
                <button v-if="r.preview" class="btn sm" :disabled="r.busy" @click="saveDocket(r)">Save docket</button>
                <button class="btn ghost sm" @click="r.pickOpen = !r.pickOpen">{{ r.pickOpen ? 'Close' : r.docket ? 'Change docket' : 'Choose docket' }}</button>
              </div>
              <div v-if="r.pickOpen" class="panel">
                <input v-model="r.search" placeholder="Search this make's dockets (name or code)" aria-label="Search dockets" />
                <button v-for="d in dk.candidates(r.lot, r.search)" :key="d.id" class="opt" :disabled="r.busy" @click="tryDocket(r, d)"><b>{{ d.model }}</b><span class="muted small">{{ d.cc ? d.cc + ' cc' : '' }}</span></button>
                <p v-if="!dk.candidates(r.lot, r.search).length" class="muted small">No docket found.</p>
              </div>
              <div v-if="r.note" :class="r.noteOk ? 'okmsg' : 'warnbox'" style="margin-top: 8px">{{ r.note }}</div>
            </div>
          </div>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { offerPricing, fmtMytDateTime, docketLine } from '@aim/core'

const db = useDb()
const { user } = useAuth()
const recs = useRecommend()
const board = useMarginBoard()
const dk = useDocketSave()
const refs = useReference()
const rows = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), msg = ref(''), copied = ref(false)
const title = ref('Japan auction cars: import prices')
const intro = ref(''), wa = ref(''), token = ref(''), published = ref<string | null>(null), liveCars = ref(0), linkCopied = ref(false)
const waOk = computed(() => wa.value.replace(/[^0-9]/g, '').length >= 8)      // customers need a number to reach us on
const pubCount = computed(() => rows.value.filter((r) => r.p.importMyr != null && !r.preview).length)
// the link goes out on the public AIM address (the hub is for staff only); when testing on this PC it stays on this PC
const linkBase = () => (/^(localhost|127\.0\.0\.1)$/.test(location.hostname) ? location.origin : outsiderUrl())
const link = computed(() => (token.value && import.meta.client ? `${linkBase()}/p/${token.value}` : ''))
async function loadLink() { const { data } = await db.rpc('promo_link_get'); if (data) { token.value = data.token; intro.value = data.intro || ''; wa.value = data.whatsapp || ''; published.value = data.published_at; liveCars.value = data.cars } }
async function publish() {
  if (!waOk.value) { err.value = 'Type our WhatsApp number first, so customers can reach us.'; return }
  const ok = rows.value.filter((r) => r.p.importMyr != null && !r.preview)
  if (!ok.length) { err.value = 'No car has a price yet, so there is nothing to publish.'; return }
  busy.value = true; err.value = ''; msg.value = ''
  try {
    const cars = ok.map((r) => ({ lot_id: r.lot.id, title: `${r.lot.brand} ${r.lot.model}`, year: r.lot.mfg_year, km: r.lot.mileage_km, grade: r.lot.grade, venue: r.lot.venue, body_myr: Math.round(r.p.bodyMyr), agent_myr: Math.round(r.p.agentMyr), import_myr: Math.round(r.p.importMyr), basis: r.basis,
      // the whole working, so the customer's page can show it and let them try their own CIF and fees
      body_jpy: r.p.bodyJpy, agent_jpy: r.p.agentJpy, rate: board.rate.value, duty_myr: Math.round(r.duty), port_myr: Math.round(board.fees.value.portMyr), inland_myr: Math.round(board.fees.value.inlandMyr), ap_fee_myr: Math.round(board.fees.value.apFeeMyr) }))
    const { data, error } = await db.rpc('promo_publish', { p_rows: cars, p_intro: intro.value, p_whatsapp: wa.value })
    if (error) throw error
    msg.value = `Published ${data} car(s). The link is ready to send.` + (ok.length < rows.value.length ? ` ${rows.value.length - ok.length} car(s) without a price, or with a docket not saved yet, were left out.` : '')
    await loadLink()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function newLink() {
  if (!await askYes('The old link stops working at once. Anyone who has it will see "not valid". Make a new link?', { title: 'New link', ok: 'Make a new link' })) return
  busy.value = true
  try { const { error } = await db.rpc('promo_link_new'); if (error) throw error; await loadLink() } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function copyLink() { try { await navigator.clipboard.writeText(link.value); linkCopied.value = true; setTimeout(() => (linkCopied.value = false), 2000) } catch { err.value = 'Could not copy. Select the link and copy by hand.' } }
const myr = (n: number | null) => (n == null ? '–' : Math.round(n).toLocaleString('en-US'))

function reprice(r: any) {
  // the car price: the recommended bid (what the same model and trim sold for), as on the Cars page and the car page; else the usual winning price; else the starting price
  const start = r.lot.start_price_jpy > 0 ? r.lot.start_price_jpy : null
  const body = r.rec || r.hist || start
  r.startOnly = !r.rec && !r.hist && !!start
  r.p = offerPricing({ historyJpy: body, rate: board.rate.value, dutyMyr: r.duty, portMyr: board.fees.value.portMyr, inlandMyr: board.fees.value.inlandMyr, apFeeMyr: board.fees.value.apFeeMyr })
  r.why = !body ? 'no usual winning price or starting price' : r.duty == null ? 'no docket yet: choose one below' : 'no exchange rate'
  r.basis = r.rec ? 'Body price = recommended bid (what the same model and trim sold for)' : r.hist ? `Body price = usual winning price (${r.histN} recent sales)` : body ? 'Body price = starting price: no comparable sales, so the real price may be higher' : ''
}
async function build() {
  await Promise.all([board.load(), recs.load(true)])
  const refData = await refs.load()
  const ids = recs.ids.value
  const lots: any[] = []
  for (let i = 0; i < ids.length; i += 100) {
    const { data, error } = await db.from('lots').select('*').in('id', ids.slice(i, i + 100)).gt('bid_deadline', new Date().toISOString())
    if (error) throw error
    lots.push(...(data || []))
  }
  const dec = new Map<string, string>()
  for (let i = 0; i < ids.length; i += 100) {
    const { data } = await db.from('lot_docket_decisions').select('lot_id,docket_id').in('lot_id', ids.slice(i, i + 100))
    for (const d of data || []) if (d.docket_id) dec.set(d.lot_id, d.docket_id)
  }
  const rec = new Map<string, number>()
  for (let i = 0; i < lots.length; i += 60) {
    const { data } = await db.rpc('lite_card_prices', { p_ids: lots.slice(i, i + 60).map((l) => l.id) })
    for (const x of data || []) if (x.price_jpy > 0) rec.set(x.id, Number(x.price_jpy))
  }
  const byId = new Map(board.lots.value.map((l) => [l.id, l]))
  rows.value = lots.map((lot) => {
    const b = byId.get(lot.id)
    const r = reactive<any>({ lot, rec: rec.get(lot.id) || null, hist: b?.history?.price || null, histN: b?.history?.n, duty: b?.dutyMyr ?? null, docket: refData.dockets.find((d) => d.id === dec.get(lot.id)) || null, preview: false, pickOpen: false, search: '', busy: false, note: '', noteOk: false, showBk: false, p: null, why: '', basis: '' })
    reprice(r)
    return r
  }).sort((a: any, b: any) => (a.lot.brand + a.lot.model).localeCompare(b.lot.brand + b.lot.model))
}

/** A docket picked on the card: the price comes out at once so it can be checked; nothing is saved until "Save docket". */
async function tryDocket(r: any, d: any) {
  r.busy = true; r.note = ''; r.noteOk = false
  try {
    const t = await dk.trial(d, r.lot)
    if (!t.cost) { r.note = 'The duty cannot be worked out with this docket: ' + (t.notes.join('; ') || 'register date or exchange rate missing') + '.'; return }
    r.docket = d; r.duty = t.cost.duty_myr; r.preview = true; r.pickOpen = false; r.search = ''
    reprice(r); r.showBk = true
    r.note = 'Check the breakdown above. Press Save docket to keep it for this car.'; r.noteOk = true
  } catch (e: any) { err.value = e.message } finally { r.busy = false }
}
async function saveDocket(r: any) {
  r.busy = true; err.value = ''
  try {
    if (!await dk.confirm(r.docket, r.lot, r.duty)) return
    const cost = await dk.save(r.docket, r.lot, 'chosen by staff on the Offer report')
    r.duty = cost ? cost.duty_myr : null; r.preview = false; reprice(r)
    r.note = cost ? `Docket saved. Duty ${myr(cost.duty_myr)}. The same car will use it next time.` : 'Docket saved, but the duty could not be worked out.'; r.noteOk = true
    board.loaded.value = false
  } catch (e: any) { err.value = e.message } finally { r.busy = false }
}

async function remove(id: string) { try { await recs.toggle(id); rows.value = rows.value.filter((r) => r.lot.id !== id) } catch (e: any) { err.value = e.message } }
async function clearAll() {
  if (!await askYes('Take every car off the list?', { title: 'Clear the list', ok: 'Take all off', danger: true })) return
  busy.value = true
  try { const { error } = await db.from('recommend_picks').delete().in('lot_id', recs.ids.value); if (error) throw error; recs.ids.value = []; rows.value = [] } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
function text() {
  const ok = rows.value.filter((r) => r.p.importMyr != null && !r.preview)
  return [title.value, '', ...ok.map((r, i) => `${i + 1}. ${r.lot.brand} ${r.lot.model} ${r.lot.mfg_year || ''}${r.lot.grade ? ' · grade ' + r.lot.grade : ''}${r.lot.mileage_km != null ? ' · ' + r.lot.mileage_km.toLocaleString('en-US') + ' km' : ''}\n   Body RM ${myr(r.p.bodyMyr)} + agent & shipping RM ${myr(r.p.agentMyr)} = import price RM ${myr(r.p.importMyr)}`), '', 'Import price includes duty, port clearance, inland transfer and AP fee. Add your own margin.'].join('\n')
}
async function copyText() { try { await navigator.clipboard.writeText(text()); copied.value = true; setTimeout(() => (copied.value = false), 2000) } catch { err.value = 'Could not copy. Select the cars and copy by hand.' } }
// Print / save as PDF: the same A4 landscape report as the old auction project, three cars to a page, with the photos, the auction sheet and the whole price working
const myTime = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kuala_Lumpur', hour: '2-digit', minute: '2-digit', hour12: false })
const myDate = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kuala_Lumpur' })
async function printPage() {
  const ok = rows.value.filter((r) => r.p.importMyr != null && !r.preview)
  if (!ok.length) { err.value = 'No car has a price yet, so there is nothing to print. Choose a docket on the cars without a price.'; return }
  busy.value = true; err.value = ''; msg.value = ''
  try {
    const f = board.fees.value
    const cars = ok.map((r) => {
      const l = r.lot, ph = reportPhotos(l.photos), dl = r.docket ? docketLine(r.docket, l.mfg_year, l.mfg_month || l.first_reg_month) : null
      const code = l.model_code ? String(l.model_code).replace(/^[0-9A-Z]{2,4}-/, '') : ''
      return {
        brand: l.brand, model: l.model, code: l.model_code, year: l.mfg_year, month: l.mfg_month ?? l.first_reg_month, fuel: l.fuel, color: l.color,
        mileage: l.mileage_km, engine_cc: l.engine_cc, transmission: l.transmission, drive: l.drive, grade: l.grade, venue: l.venue, lot_no: l.lot_no,
        auction_date: myDate.format(new Date(l.bid_deadline)), deadline_time: myTime.format(new Date(l.bid_deadline)),
        doors: l.doors, seats: l.seats, inspection_until: l.inspection_until,
        history_price_jpy: r.p.bodyJpy, history_note: r.basis, rate: board.rate.value,
        body_myr: r.p.bodyMyr, agent_jpy: r.p.agentJpy, agent_myr: r.p.agentMyr,
        duty_myr: r.duty, port_myr: f.portMyr || 0, inland_myr: f.inlandMyr || 0, ap_fee_myr: f.apFeeMyr || 0, import_myr: r.p.importMyr,
        sales_points: l.sales_points || null, inspector_report: l.inspector_report_en || l.inspector_report || null,
        category: `${l.brand} ${String(l.model).split(' ')[0]}${code ? ' · ' + code : ''}`,
        cover: ph.cover, interior: ph.interior, more: ph.more, sheet: l.sheet_url || null,
        has_docket: !!r.docket, docket_name: r.docket?.model || null, docket_jpy: dl?.jpy ?? null,
      }
    }).sort((a, b) => a.category.localeCompare(b.category))
    await printOfferReport(cars)
    if (ok.length < rows.value.length) msg.value = `${rows.value.length - ok.length} car(s) without a price, or with a docket not saved yet, were left out of the report.`
  } catch (e: any) { err.value = e?.message || 'Could not build the report' } finally { busy.value = false }
}
async function saveBatch() {
  busy.value = true; err.value = ''; msg.value = ''
  try {
    const b = await db.from('offer_batches').insert({ car_count: rows.value.length }).select('id').single()
    if (b.error) throw b.error
    const cars = rows.value.map((r) => ({ batch_id: b.data.id, lot_id: r.lot.id, tier: 'top', model_brand: r.lot.brand, model_name: r.lot.model, lot: r.lot, cost: { duty_myr: r.duty, docket: r.docket?.model || null, body_myr: r.p.bodyMyr, agent_myr: r.p.agentMyr, import_myr: r.p.importMyr, title: title.value, by: user.value?.id } }))
    const c = await db.from('offer_batch_cars').insert(cars)
    if (c.error) throw c.error
    msg.value = `Saved: ${cars.length} car(s).`
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
onMounted(async () => { try { await Promise.all([build(), loadLink().catch(() => {})]) } catch (e: any) { err.value = e.message } finally { loading.value = false } })
</script>

<style scoped>
.offer { grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); align-items: start; }
.car { padding: 0; overflow: hidden; display: flex; flex-direction: column; }
.ph { padding: 12px 14px 0; }
.body { padding: 12px 14px 14px; }
.spec { width: 100%; border-collapse: collapse; margin-top: 8px; } .spec td { padding: 5px 0; border-bottom: 1px solid var(--line); } .spec td:first-child { color: var(--mu); }
.r { text-align: right; } .sum td { border-top: 2px solid var(--line); color: inherit !important; }
.warnbox { background: rgba(255, 170, 0, .12); border: 1px solid rgba(255, 170, 0, .4); border-radius: 8px; padding: 8px 10px; margin-top: 8px; font-size: 13px; }
/* the toolbar: the field and its buttons stand on one line, all the same height; the rate note sits under them */
.tbar { gap: 10px; margin-bottom: 14px; justify-content: flex-start; align-items: flex-end; }
.tbar .btn, .tbar input { height: 40px; box-sizing: border-box; }
.tbar .btn { display: inline-flex; align-items: center; justify-content: center; line-height: 1; white-space: nowrap; }
.ttl { width: 260px; max-width: 100%; }
.rnote { flex: 1 1 100%; }
.pubrow { align-items: flex-end; }
.pubrow .btn, .pubrow input { height: 40px; box-sizing: border-box; }
.pubrow .btn { display: inline-flex; align-items: center; justify-content: center; line-height: 1; white-space: nowrap; }
@media (max-width: 600px) { .ttl { width: 100%; } .tbar label.f { flex: 1 1 100%; } }
/* the link row: the field and its three buttons share one height and one baseline */
.lbtn { display: inline-flex; align-items: center; justify-content: center; box-sizing: border-box; height: 40px; padding: 0 14px; line-height: 1; text-decoration: none; white-space: nowrap; }
.linkrow input { height: 40px; box-sizing: border-box; }
.car:has(.bkd[open]) .spec.top tr:not(.sum) { display: none; }      /* the open breakdown shows those lines itself */
.yn { display: block; font-size: 12px; color: var(--mu2); margin-top: 1px; }
.bkd { margin-top: 10px; border-top: 1px solid var(--line); padding-top: 8px; }
.bkd summary { cursor: pointer; font-size: 13px; color: var(--ac); list-style: none; display: flex; align-items: center; gap: 6px; min-height: 32px; }
.bkd summary::-webkit-details-marker { display: none; }
.bkd summary::before { content: '▸'; font-size: 11px; transition: transform .15s; }
.bkd[open] summary::before { transform: rotate(90deg); }
.bkd .spec td { vertical-align: top; }
.dkb { margin-top: 12px; padding-top: 10px; border-top: 1px solid var(--line); display: grid; gap: 8px; }
.dkl { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; min-width: 0; }
.dkl b { font-size: 13.5px; overflow-wrap: anywhere; }
.dka { display: flex; gap: 8px; flex-wrap: wrap; }
.dka .btn { min-height: 38px; }
.panel { display: grid; gap: 6px; max-height: 280px; overflow: auto; }
.opt { display: flex; justify-content: space-between; align-items: center; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; min-height: 44px; cursor: pointer; text-align: left; color: inherit; }
.opt:hover { border-color: var(--ac); }
.opt b { font-size: 13.5px; overflow-wrap: anywhere; }
.opt span { flex: none; }
@media print { .noprint, .sub { display: none !important; } }
</style>
