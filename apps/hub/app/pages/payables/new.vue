<template>
  <div class="om nw">
    <BackLink to="/payables">Payables</BackLink>
    <h1 style="margin-top: 8px">{{ editId ? 'Edit purchase invoice' : 'New purchase invoice' }}</h1>
    <p class="sub">Start from the supplier's paper, then choose which cars it covers and type each car's costs as printed. Saving puts the invoice in Payables with its due date and makes each car's costs confirmed.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else class="nwform" novalidate @submit.prevent="save">
      <div class="card" aria-label="Who and which invoice">
        <h2><span class="step">1</span> The invoice</h2>
        <div class="omgrid">
          <div class="f omwide"><span class="pylab">Payee <button type="button" class="ac small pyadd-payee" @click="newPayee">+ Add new payee</button></span><select v-model="f.payee_id" aria-label="Payee" @change="payeeChanged"><option value="">Choose the payee</option><option v-for="p in payees.filter((x) => x.active)" :key="p.id" :value="p.id">{{ p.name }}{{ p.invoiced_by ? ' (' + p.invoiced_by + ')' : '' }}</option></select></div>
          <label class="f">Venue<select v-model="f.venue_id"><option value="">{{ payee && payee.venues.length ? 'Not a venue / all' : 'No venues for this payee' }}</option><option v-for="v in (payee?.venues || []).filter((x: any) => x.active)" :key="v.id" :value="v.id">{{ v.name }}</option></select></label>
          <label class="f">Invoice no.<input v-model="f.invoice_no" placeholder="As printed on the invoice" /></label>
          <label class="f">Total on the invoice (optional)<span class="pycur"><i>¥</i><NumInput :model-value="numOrNull(f.check_total)" placeholder="To check" @update:model-value="f.check_total = str($event)" /></span></label>
          <label class="f">Invoice date<input v-model="f.invoice_date" type="date" /></label>
          <label class="f">Due date<input v-model="f.due_date" type="date" /><span v-if="dueHint" class="muted small">{{ dueHint }}</span></label>
          <label class="f">Note (optional)<input v-model="f.note" /></label>
          <div class="f omwide">Invoice file (PDF or picture)
            <FileDrop accept="application/pdf,image/*" :disabled="up" :model-value="file.path ? ({ name: file.name } as File) : null" aria-label="Invoice file" @change="pickFile" />
            <span v-if="up" class="muted small">Uploading ...</span></div>
        </div>
      </div>
      <div class="card" aria-label="Cars">
        <h2><span class="step">2</span> Which cars does it cover? <span class="muted small">{{ sel.size }} ticked</span></h2>
        <input v-model="q" class="pyq" placeholder="Search by car no., name, chassis, lot" aria-label="Search cars" />
        <div ref="box" class="pycars">
          <label v-for="c in pickList" :key="c.id" class="pyrow" :class="{ on: sel.has(c.id) }">
            <input type="checkbox" :checked="sel.has(c.id)" @change="toggle(c)" />
            <span class="nwwhat"><b>{{ c.no }} · {{ c.car }}</b><span class="muted small">{{ [c.chassis, [c.house, c.lot_no ? 'lot ' + c.lot_no : ''].filter(Boolean).join(' '), c.sale_date ? omDay(c.sale_date) : ''].filter(Boolean).join(' · ') }}</span>
              <span v-if="c.has_price_line && !mine(c.id)" class="pywarn small">Already has a car price invoice</span></span>
            <b class="pypr">{{ c.won_price ? yen(c.won_price) : '—' }}</b>
          </label>
          <p v-if="!pickList.length" class="muted small pynone">No won car matches.</p>
        </div>
      <div v-for="c in selCars" :key="c.id" class="pycar" :aria-label="'Lines for ' + c.no">
        <h3>{{ c.no }} · {{ c.car }} <span class="muted small">{{ c.chassis }}</span></h3>
        <p v-if="c.has_price_line && !editId" class="muted small pyhad">The car price is already on another invoice, so it is left empty. Type only the costs on this paper.</p>
        <div class="pyl pylh" aria-hidden="true"><span>Cost</span><span>Before tax</span><span>Tax</span><span class="pyr">With tax</span><span></span></div>
        <div v-for="(l, i) in lines[c.id]" :key="i" class="pyl">
          <div v-if="l.fixed" class="pyit"><b>{{ kindOf(l.kind).label }}</b><span class="muted small" lang="ja">{{ kindOf(l.kind).ja }}</span></div>
          <div v-else class="pyit pyadd"><select v-model="l.kind" aria-label="Cost" @change="kindChanged(l)"><option v-for="k in addKinds(c.id, l)" :key="k.key" :value="k.key">{{ k.label }}</option></select><input v-if="l.kind === 'other'" v-model="l.label" placeholder="Name" aria-label="Name of the cost" /></div>
          <label class="pyamt"><span class="pycap">Before tax</span><span class="pycur"><i>¥</i><NumInput :model-value="numOrNull(l.amount)" :aria-label="kindOf(l.kind).label + ' before tax'" @update:model-value="l.amount = str($event); autoTax(l)" /></span></label>
          <label class="pyamt"><span class="pycap">Tax</span><span v-if="kindOf(l.kind).noTax" class="pynotax muted small">No tax</span><span v-else class="pycur"><i>¥</i><NumInput :model-value="numOrNull(l.tax)" :aria-label="kindOf(l.kind).label + ' tax'" @update:model-value="l.tax = str($event); l.auto = false" /></span></label>
          <span class="pyr pysum"><span class="pycap">With tax</span>{{ num(l.amount) + num(l.tax) ? yen(num(l.amount) + num(l.tax)) : '—' }}</span>
          <span class="pyend"><button v-if="!l.fixed" type="button" class="ac small pyx" @click="lines[c.id].splice(i, 1)">Remove</button><span v-else-if="l.refundable" class="pyref small" title="Comes back when the car is exported or re-registered">Refundable</span></span>
        </div>
        <div class="pyfoot"><button type="button" class="ac small pyx" @click="lines[c.id].push(newLine('other'))">+ Add another cost</button>
          <span class="muted small">Before tax {{ yen(carSum(c.id, 'amount')) }} · tax {{ yen(carSum(c.id, 'tax')) }} · car total <b>{{ yen(carTotal(c.id)) }}</b></span></div>
        <p v-if="c.won_price && carPrice(c.id) && carPrice(c.id) !== Number(c.won_price)" class="pywarn small">The car price here is not the won price on the car file ({{ yen(c.won_price) }}).</p>
      </div>
      </div>
      <div class="card nwsum" aria-label="Total">
        <div class="omkv"><span>Invoice total<span class="muted small pysplit">before tax {{ yen(selCars.reduce((a, c) => a + carSum(c.id, 'amount'), 0)) }} · tax {{ yen(selCars.reduce((a, c) => a + carSum(c.id, 'tax'), 0)) }}</span></span><b>{{ yen(total) }}</b></div>
        <p v-if="checkNum != null" class="small pymatch" :class="checkNum === total ? 'good' : 'bad'">{{ checkNum === total ? 'Matches the invoice ✓' : 'Does not match ' + yen(checkNum) + ' on the paper (difference ' + yen(total - checkNum) + ')' }}</p>
        <div class="omrow omactions"><button class="btn omb" :disabled="busy || up">{{ busy ? 'Saving ...' : 'Save the invoice' }}</button><NuxtLink to="/payables" class="btn ghost omb">Cancel</NuxtLink></div>
      </div>
    </form>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
import { payFilePut } from '../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
// the costs every auction invoice has, in the order of the paper; an empty one is not saved. ja = the column name printed on the invoice
const KINDS = [{ key: 'car_price', label: 'Car price', ja: '車両金額', refundable: false, fixed: true }, { key: 'recycling', label: 'Recycle fee', ja: 'R預託金 (リサイクル預託金)', refundable: true, fixed: true, noTax: true },
  { key: 'auto_tax', label: 'Automobile tax', ja: '自税相当額 (自動車税)', refundable: true, fixed: true }, { key: 'auction_fee', label: 'Auction fee', ja: '落札料', refundable: false, fixed: true },
  { key: 'transport', label: 'Inland transport', ja: '陸送代', refundable: false, fixed: true }, { key: 'relisting', label: 'Relisting fee', ja: '出品料', refundable: false }, { key: 'handling', label: 'Handling fee', ja: '取扱手数料', refundable: false }, { key: 'ocean_freight', label: 'Shipping fee', ja: '海上運賃', refundable: false, free: true },
  { key: 'insurance', label: 'Insurance', ja: '保険料', refundable: false, free: true },
  { key: 'customs_inspection', label: 'Customs inspection', ja: '通関検査料', refundable: false },
  { key: 'port_charges', label: 'Port charges', ja: '港湾諸費用', refundable: false },
  { key: 'document', label: 'Documents', ja: '書類費用', refundable: false },
  { key: 'export_handling', label: 'Export handling fee', ja: '輸出手数料', refundable: false },
  { key: 'deregistration', label: 'Deregistration', ja: '抹消登録料', refundable: false },
  { key: 'inspection_attendance', label: 'Inspection attendance', ja: '検査立会料', refundable: false },
  { key: 'vessel_loading', label: 'Vessel loading', ja: '船積料', refundable: false },
  { key: 'radiation', label: 'Radiation inspection', ja: '放射線検査', refundable: false },
  { key: 'accessories_transfer', label: 'Accessories transfer', ja: '付属品移送費', refundable: false },
  { key: 'plate_postage', label: 'Plate postage', ja: '打刻確認・プレート郵送', refundable: false },
  { key: 'other', label: 'Other', ja: 'その他', refundable: false }]
const kindOf = (key: string) => KINDS.find((k) => k.key === key) || KINDS[KINDS.length - 1]
// an added cost cannot repeat a row the car already has (that would count it twice); only Other can be used many times
const addKinds = (id: string, l: any) => KINDS.filter((k) => k.key === l.kind || k.key === 'other' || (!k.fixed && !(lines.value[id] || []).some((x) => x.kind === k.key)))
const editId = computed(() => String(route.query.id || ''))
const payees = ref<any[]>([]), cars = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(false), q = ref('')
const today = new Date().toISOString().slice(0, 10)
const f = ref<any>({ payee_id: '', venue_id: '', invoice_no: '', invoice_date: today, sale_date: '', due_date: '', check_total: '', note: '' })
const up = ref(false), file = ref({ path: '', name: '' })
async function pickFile(e: Event) {
  const x = (e.target as HTMLInputElement).files?.[0]; if (!x) return
  if (x.size > 25 * 1024 * 1024) { err.value = 'The file is over 25 MB'; return }
  up.value = true; err.value = ''
  try { file.value = { path: await payFilePut(db, x, x.name), name: x.name } } catch (z: any) { err.value = z.message }
  up.value = false
}
const box = ref<HTMLElement | null>(null)
const sel = ref(new Set<string>()), lines = ref<Record<string, any[]>>({})
const payee = computed(() => payees.value.find((p) => p.id === f.value.payee_id) || null)
const newLine = (kind: string, fixed = false) => ({ kind, label: '', amount: '', tax: '', refundable: kindOf(kind).refundable, fixed, auto: true })
const fixedLines = () => KINDS.filter((k) => k.fixed).map((k) => newLine(k.key, true))
const autoTax = (l: any) => { if (l.auto && !kindOf(l.kind).noTax && !kindOf(l.kind).free) l.tax = num(l.amount) ? String(Math.floor(num(l.amount) / 10)) : '' }      // Japan consumption tax, 10%
const carSum = (id: string, k: 'amount' | 'tax') => (lines.value[id] || []).reduce((a, l) => a + num(l[k]), 0)
const carPrice = (id: string) => (lines.value[id] || []).filter((l) => l.kind === 'car_price').reduce((a, l) => a + num(l.amount), 0)
const mine = (id: string) => sel.value.has(id)
const pickList = computed(() => { const t = q.value.trim().toLowerCase(); return cars.value.filter((c) => mine(c.id) || !t || [c.no, c.car, c.chassis, c.lot_no, c.house].join(' ').toLowerCase().includes(t)).sort((a, b) => String(a.no).localeCompare(String(b.no), undefined, { numeric: true })) })
const selCars = computed(() => cars.value.filter((c) => sel.value.has(c.id)))
const num = (x: unknown) => Math.round(Number(String(x ?? '').replace(/[, ]/g, '')) || 0)
// the boxes show thousands commas while typing (NumInput); the page keeps the digits as text
const numOrNull = (x: unknown) => (String(x ?? '') === '' ? null : num(x))
const str = (v: number | null) => (v == null ? '' : String(v))
const carTotal = (id: string) => (lines.value[id] || []).reduce((a, l) => a + num(l.amount) + num(l.tax), 0)
const total = computed(() => selCars.value.reduce((a, c) => a + carTotal(c.id), 0))
const checkNum = computed(() => (String(f.value.check_total).trim() === '' ? null : num(f.value.check_total)))
function toggle(c: any) {
  const s = new Set(sel.value)
  if (s.has(c.id)) s.delete(c.id)
  else {
    s.add(c.id)
    if (!lines.value[c.id]) {
      const ls = fixedLines()
      // the car price is already on another invoice: leave it empty, and have a row ready for what usually comes later
      if (c.has_price_line) ls.push(newLine('relisting'))
      else if (c.won_price) { ls[0]!.amount = String(c.won_price); autoTax(ls[0]) }
      lines.value[c.id] = ls
    }
  }
  sel.value = s
}
function kindChanged(l: any) { l.refundable = kindOf(l.kind).refundable; if (kindOf(l.kind).noTax || (kindOf(l.kind).free && l.auto)) l.tax = ''; else autoTax(l) }
// the payee list is its own page; anything typed here would be lost, so ask first
async function newPayee() {
  const typed = f.value.payee_id || f.value.invoice_no || f.value.check_total || f.value.note || file.value.path || sel.value.size
  if (typed && !(await askYes('What you typed on this invoice is not saved yet. Leave to add a payee?', { ok: 'Add payee', cancel: 'Stay here' }))) return
  await router.push('/payables/payees?add=1')
}
function payeeChanged() { f.value.venue_id = '' }
// the auction day comes from the car files (the earliest one when the invoice covers several); the payee's term may count from it
const saleDate = computed(() => selCars.value.map((c) => String(c.sale_date || '')).filter(Boolean).sort()[0] || f.value.sale_date)
// the due date the payee's term would give (the database works it out the same way when the field is left empty)
const dueFor = computed(() => {
  const p = payee.value; if (!p) return ''
  const v = (p.venues || []).find((x: any) => x.id === f.value.venue_id)
  const k = v?.term_kind || p.term_kind, d = v?.term_kind ? v.term_days : p.term_days
  const add = (s: string, n: number) => { const t = new Date(s + 'T00:00:00'); t.setDate(t.getDate() + n); return t.toISOString().slice(0, 10) }
  if (k === 'days_after_sale') { const b = saleDate.value || f.value.invoice_date; return b ? add(b, d || 0) : '' }
  if (k === 'days_after_invoice') return f.value.invoice_date ? add(f.value.invoice_date, d || 0) : ''
  if (k === 'end_of_month') { const b = new Date((f.value.invoice_date || today) + 'T00:00:00'); return new Date(Date.UTC(b.getFullYear(), b.getMonth() + 1, 0)).toISOString().slice(0, 10) }
  if (k === 'prepaid') return f.value.invoice_date || ''
  return ''
})
const dueHint = computed(() => !payee.value ? '' : f.value.due_date ? '' : dueFor.value ? 'Left empty it becomes ' + omDay(dueFor.value) + ' from the payee\'s term.' : 'This payee has no term that gives a date: type the due date.')
onMounted(async () => {
  const [a, b] = await Promise.all([db.rpc('pay_payees_list'), db.rpc('pay_pick_cars')])
  const e = a.error || b.error
  if (e) { loading.value = false; err.value = /pay_(payees_list|pick_cars)/.test(e.message) ? 'Run supabase/migrations/142_payees.sql and 143_purchase_invoices.sql in the Supabase SQL Editor first.' : e.message; return }
  payees.value = (a.data as any[]) || []; cars.value = (b.data as any[]) || []
  if (editId.value) {
    const g = await db.rpc('pay_invoice_get', { p_id: editId.value })
    if (g.error || !g.data) { loading.value = false; err.value = g.error?.message || 'Invoice not found'; return }
    const d: any = g.data
    file.value = { path: d.file_path || '', name: d.file_name || '' }
    f.value = { payee_id: d.payee_id, venue_id: d.venue_id || '', invoice_no: d.invoice_no || '', invoice_date: d.invoice_date, sale_date: d.sale_date || '', due_date: d.due_date || '', check_total: '', note: d.note || '' }
    // saved lines go into their usual row; a second line of the same kind is added below
    for (const l of d.lines) {
      if (!l.file_id) continue
      sel.value.add(l.file_id)
      const ls = (lines.value[l.file_id] ||= fixedLines())
      let row: any = ls.find((x) => x.fixed && x.kind === l.kind && !x.amount && !x.tax)
      if (!row) ls.push(row = newLine(l.kind))
      Object.assign(row, { label: l.label, amount: l.amount ? String(l.amount) : '', tax: l.tax ? String(l.tax) : '', refundable: l.refundable, auto: false })
    }
    sel.value = new Set(sel.value)
  } else if (route.query.car) {
    const c = cars.value.find((x) => x.id === route.query.car); if (c) toggle(c)
  }
  loading.value = false
  // show the first ticked car, scrolling the list only (not the page)
  await nextTick()
  const row = box.value?.querySelector<HTMLElement>('.pyrow.on')
  if (box.value && row) box.value.scrollTop += row.getBoundingClientRect().top - box.value.getBoundingClientRect().top
})
async function save() {
  err.value = ''
  if (!selCars.value.length) { err.value = 'Tick at least one car'; return }
  // a mistyped year (20206) is still a date to the browser and the database
  if ([f.value.invoice_date, f.value.due_date].some((d) => d && !/^20\d\d-/.test(d))) { err.value = 'Check the year of the invoice date and the due date'; return }
  busy.value = true
  const payload = { ...f.value, sale_date: saleDate.value, id: editId.value || null, check_total: checkNum.value == null ? null : checkNum.value,
    lines: selCars.value.flatMap((c) => (lines.value[c.id] || []).filter((l) => num(l.amount) + num(l.tax) > 0).map((l) => ({ file_id: c.id, kind: l.kind, label: l.kind === 'other' ? l.label : kindOf(l.kind).label, amount: num(l.amount), tax: num(l.tax), refundable: l.refundable }))) }
  const { data: nid, error } = await db.rpc('pay_invoice_save', { p: payload })
  if (!error && (file.value.path || editId.value)) await db.rpc('pay_invoice_file', { p_id: nid as string, p_path: file.value.path, p_name: file.value.name })
  busy.value = false
  if (error) { err.value = error.message; return }
  await router.push('/payables?saved=1')
}
</script>

<style scoped>
.nw { max-width: 880px }
.nwform { display: grid; gap: 14px }
.nwform .card { margin: 0 }
.step { display: inline-grid; place-items: center; width: 22px; height: 22px; border-radius: 50%; background: var(--ac); color: #fff; font-size: 12px; margin-right: 8px; vertical-align: 2px }
.nwwhat { display: flex; flex-direction: column; gap: 2px; min-width: 0; overflow-wrap: anywhere }
.nwsum { position: sticky; bottom: 12px; z-index: 2 }
.bad { color: var(--bad) } .good { color: var(--ok) } .warnc { color: var(--warn) }
.pycur { position: relative; display: block }
.pycur i { position: absolute; left: 12px; top: 50%; transform: translateY(-50%); font-style: normal; color: var(--mu); pointer-events: none }
.pycur input { width: 100%; min-width: 0; padding-left: 28px !important }
.pylab { display: flex; justify-content: space-between; align-items: baseline; gap: 10px }
.pyadd-payee { background: none; border: 0; cursor: pointer; font: inherit; font-size: 13px; padding: 0 }
.pyq { width: 100%; margin: 4px 0 10px }
.pycars { max-height: 380px; overflow: auto; display: grid; gap: 8px; align-content: start }
.pyrow { display: grid; grid-template-columns: 24px minmax(0, 1fr) auto; gap: 12px; align-items: center; margin: 0; padding: 10px 12px; border: 1px solid var(--line); border-radius: 10px; cursor: pointer }
.pyrow input { width: 18px; height: 18px; margin: 0 }
.pyrow.on { border-color: var(--ac); background: rgba(255, 107, 53, .07) }
.pypr { text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums }
.pywarn { color: var(--warn) }
.pynone { padding: 0 12px }
.nwsum { padding-top: 10px; padding-bottom: 12px }
.nwsum .omkv { padding: 0 0 6px; align-items: flex-end }
.pysplit { display: block }
.pymatch { margin: 0 0 8px }
.pycar { border: 1px solid var(--line); border-radius: 12px; padding: 12px; margin-top: 12px }
.pycar h3 { margin: 0 0 8px; font-size: 14px; overflow-wrap: anywhere }
.pyhad { margin: 0 0 8px }
.pyl { display: grid; grid-template-columns: minmax(150px, 1.3fr) repeat(2, minmax(110px, 1fr)) 100px 86px; gap: 6px 12px; align-items: center; padding: 7px 0; border-top: 1px solid var(--line, #333) }
.pylh { border-top: 0; color: var(--mu); font-size: 12px; padding: 0 0 4px }
.pyit { display: flex; flex-direction: column; min-width: 0 }
.pyadd { flex-direction: row; gap: 8px; flex-wrap: wrap }
.pyl input, .pyl select { width: 100%; min-width: 0 }
.pyadd > * { flex: 1 1 110px }
.pyamt { margin: 0; min-width: 0 }
.pycap { display: none; color: var(--mu); font-size: 12px }
.pynotax { display: flex; align-items: center; height: var(--ctl-h, 40px) }
.pysum { font-weight: 600; font-variant-numeric: tabular-nums }
.pyend { text-align: right }
.pyref { color: var(--ok, #4fc27a) }
.pyx { background: none; border: 0; cursor: pointer; font: inherit; padding: 6px 0 }
.pyfoot { display: flex; justify-content: space-between; gap: 10px; flex-wrap: wrap; align-items: center; margin-top: 6px }
@media (max-width: 700px) { .pylh { display: none } .pyl { grid-template-columns: 1fr 1fr; align-items: end } .pyit, .pyadd { grid-column: 1 / -1 } .pycap { display: block } .pysum { text-align: left } .nwsum { position: static } .pyrow { grid-template-columns: 24px minmax(0, 1fr) } .pypr { grid-column: 2; text-align: left } }
</style>
