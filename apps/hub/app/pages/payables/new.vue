<template>
  <div class="om pyn">
    <BackLink to="/payables">Payables</BackLink>
    <h1>{{ editId ? 'Edit purchase invoice' : 'Key in a purchase invoice' }}</h1>
    <p class="sub">Type what the supplier's invoice says. One invoice can cover several cars: tick the cars, then the amount of each line for each car. Saving puts the invoice in Payables with its due date and makes each car's lines confirmed costs.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else novalidate @submit.prevent="save">
      <div class="card" aria-label="Who and which invoice">
        <h2>1. Who and which invoice</h2>
        <div class="omgrid">
          <label class="f">Payee<select v-model="f.payee_id" @change="payeeChanged"><option value="">Choose ...</option><option v-for="p in payees.filter((x) => x.active)" :key="p.id" :value="p.id">{{ p.name }}{{ p.invoiced_by ? ' (' + p.invoiced_by + ')' : '' }}</option></select></label>
          <label class="f">Venue<select v-model="f.venue_id"><option value="">{{ payee && payee.venues.length ? 'Not a venue / all' : 'No venues for this payee' }}</option><option v-for="v in (payee?.venues || []).filter((x: any) => x.active)" :key="v.id" :value="v.id">{{ v.name }}</option></select></label>
          <label class="f">Invoice no.<input v-model="f.invoice_no" placeholder="As printed on the invoice" /></label>
          <label class="f">Invoice date<input v-model="f.invoice_date" type="date" /></label>
          <label class="f">Sale date (the auction day)<input v-model="f.sale_date" type="date" /></label>
          <label class="f">Due date<input v-model="f.due_date" type="date" /><span class="muted small">{{ dueHint }}</span></label>
          <label class="f">Pay to account<select v-model="f.bank_id"><option value="">Not chosen</option><option v-for="b in (payee?.banks || []).filter((x: any) => x.active)" :key="b.id" :value="b.id">{{ b.purpose }} · {{ [b.bank_name, b.branch, b.account_no].filter(Boolean).join(' ') }}</option></select></label>
          <label class="f">Total printed on the invoice (to check)<input v-model="f.check_total" inputmode="numeric" placeholder="Optional" /></label>
          <label class="f omwide">Invoice file (PDF or picture)
            <input type="file" accept="application/pdf,image/*" :disabled="up" @change="pickFile" />
            <span v-if="up" class="muted small">Uploading ...</span><span v-else-if="file.path" class="muted small">{{ file.name }}</span></label>
          <label class="f omwide">Note<input v-model="f.note" /></label>
        </div>
      </div>
      <div class="card" aria-label="Cars">
        <h2>2. Which cars it covers</h2>
        <input v-model="q" class="pyq" placeholder="Search by car no., name, chassis, lot" aria-label="Search cars" />
        <div class="pycars">
          <label v-for="c in pickList" :key="c.id" class="pycar" :class="{ on: sel.has(c.id) }"><input type="checkbox" :checked="sel.has(c.id)" @change="toggle(c)" />
            <span><b>{{ c.no }} · {{ c.car }}</b><span class="muted small">{{ [c.chassis, c.house, c.lot_no ? 'lot ' + c.lot_no : '', c.sale_date ? omDay(c.sale_date) : ''].filter(Boolean).join(' · ') }}{{ c.has_price_line && !mine(c.id) ? ' · already has a car price invoice' : '' }}</span></span></label>
          <p v-if="!pickList.length" class="muted small">No won car matches.</p>
        </div>
      </div>
      <div v-for="c in selCars" :key="c.id" class="card" :aria-label="'Lines for ' + c.no">
        <h2>{{ c.no }} · {{ c.car }} <span class="muted small">{{ c.chassis }}</span></h2>
        <div class="pyl" v-for="(l, i) in lines[c.id]" :key="i">
          <label class="f">Line<select v-model="l.kind" @change="kindChanged(l)"><option v-for="k in KINDS" :key="k.key" :value="k.key">{{ k.label }}</option></select></label>
          <label v-if="l.kind === 'other'" class="f">Name<input v-model="l.label" /></label>
          <label class="f">Amount ¥<input v-model="l.amount" inputmode="numeric" /></label>
          <label class="f">Tax ¥<input v-model="l.tax" inputmode="numeric" /></label>
          <label class="pychk"><input v-model="l.refundable" type="checkbox" /> Refundable</label>
          <button type="button" class="ac small pyx" :aria-label="'Remove this line'" @click="lines[c.id].splice(i, 1)">Remove</button>
        </div>
        <div class="pyfoot"><button type="button" class="ac small pyx" @click="lines[c.id].push(newLine('other'))">+ Add line</button>
          <span class="muted small">Car total <b>{{ yen(carTotal(c.id)) }}</b><template v-if="c.won_price"> · won price on the car file {{ yen(c.won_price) }}</template></span></div>
      </div>
      <div class="card pytot" aria-label="Total">
        <span>Invoice total</span><b>{{ yen(total) }}</b>
        <span v-if="checkNum != null" :class="checkNum === total ? 'pyok' : 'pybad'">{{ checkNum === total ? 'Matches the invoice ✓' : 'Does not match ' + yen(checkNum) + ' (difference ' + yen(total - checkNum) + ')' }}</span>
      </div>
      <div class="pyact"><button class="btn omb" :disabled="busy || up">{{ busy ? 'Saving ...' : 'Save purchase invoice' }}</button><NuxtLink to="/payables" class="btn ghost">Cancel</NuxtLink></div>
    </form>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
import { payFilePut } from '../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const KINDS = [{ key: 'car_price', label: 'Car price', refundable: false }, { key: 'auction_fee', label: 'Auction / bid fee', refundable: false }, { key: 'relisting', label: 'Relisting fee', refundable: false }, { key: 'transport', label: 'Transport', refundable: false },
  { key: 'auto_tax', label: 'Automobile tax equivalent', refundable: true }, { key: 'recycling', label: 'Recycling deposit', refundable: true }, { key: 'other', label: 'Other', refundable: false }]
const editId = computed(() => String(route.query.id || ''))
const payees = ref<any[]>([]), cars = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(false), q = ref('')
const today = new Date().toISOString().slice(0, 10)
const f = ref<any>({ payee_id: '', venue_id: '', invoice_no: '', invoice_date: today, sale_date: '', due_date: '', bank_id: '', check_total: '', note: '' })
const up = ref(false), file = ref({ path: '', name: '' })
async function pickFile(e: Event) {
  const x = (e.target as HTMLInputElement).files?.[0]; if (!x) return
  up.value = true; err.value = ''
  try { file.value = { path: await payFilePut(db, x, x.name), name: x.name } } catch (z: any) { err.value = z.message }
  up.value = false
}
const sel = ref(new Set<string>()), lines = ref<Record<string, any[]>>({})
const payee = computed(() => payees.value.find((p) => p.id === f.value.payee_id) || null)
const newLine = (kind: string) => ({ kind, label: '', amount: '', tax: '', refundable: !!KINDS.find((k) => k.key === kind)?.refundable })
const mine = (id: string) => sel.value.has(id)
const pickList = computed(() => { const t = q.value.trim().toLowerCase(); return cars.value.filter((c) => mine(c.id) || !t || [c.no, c.car, c.chassis, c.lot_no, c.house].join(' ').toLowerCase().includes(t)) })
const selCars = computed(() => cars.value.filter((c) => sel.value.has(c.id)))
const num = (x: unknown) => Math.round(Number(String(x ?? '').replace(/[, ]/g, '')) || 0)
const carTotal = (id: string) => (lines.value[id] || []).reduce((a, l) => a + num(l.amount) + num(l.tax), 0)
const total = computed(() => selCars.value.reduce((a, c) => a + carTotal(c.id), 0))
const checkNum = computed(() => (String(f.value.check_total).trim() === '' ? null : num(f.value.check_total)))
function toggle(c: any) {
  const s = new Set(sel.value)
  if (s.has(c.id)) s.delete(c.id)
  else { s.add(c.id); if (!lines.value[c.id]) { const ls = [newLine('car_price'), newLine('auction_fee')]; if (c.won_price) (ls[0] as any).amount = String(c.won_price); lines.value[c.id] = ls } }
  sel.value = s
}
function kindChanged(l: any) { l.refundable = !!KINDS.find((k) => k.key === l.kind)?.refundable }
function payeeChanged() { f.value.venue_id = ''; const b = (payee.value?.banks || []).filter((x: any) => x.active); f.value.bank_id = b.length === 1 ? b[0].id : '' }
// the due date the payee's term would give (the database works it out the same way when the field is left empty)
const dueFor = computed(() => {
  const p = payee.value; if (!p) return ''
  const v = (p.venues || []).find((x: any) => x.id === f.value.venue_id)
  const k = v?.term_kind || p.term_kind, d = v?.term_kind ? v.term_days : p.term_days
  const add = (s: string, n: number) => { const t = new Date(s + 'T00:00:00'); t.setDate(t.getDate() + n); return t.toISOString().slice(0, 10) }
  if (k === 'days_after_sale') { const b = f.value.sale_date || f.value.invoice_date; return b ? add(b, d || 0) : '' }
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
    f.value = { payee_id: d.payee_id, venue_id: d.venue_id || '', invoice_no: d.invoice_no || '', invoice_date: d.invoice_date, sale_date: d.sale_date || '', due_date: d.due_date || '', bank_id: d.bank_id || '', check_total: '', note: d.note || '' }
    for (const l of d.lines) { if (!l.file_id) continue; sel.value.add(l.file_id); (lines.value[l.file_id] ||= []).push({ kind: l.kind, label: l.label, amount: String(l.amount), tax: l.tax ? String(l.tax) : '', refundable: l.refundable }) }
    sel.value = new Set(sel.value)
  } else if (route.query.car) {
    const c = cars.value.find((x) => x.id === route.query.car); if (c) toggle(c)
    if (c?.sale_date) f.value.sale_date = c.sale_date
  }
  loading.value = false
})
async function save() {
  err.value = ''
  if (!selCars.value.length) { err.value = 'Tick at least one car'; return }
  busy.value = true
  const payload = { ...f.value, id: editId.value || null, check_total: checkNum.value == null ? null : checkNum.value,
    lines: selCars.value.flatMap((c) => (lines.value[c.id] || []).filter((l) => num(l.amount) + num(l.tax) > 0).map((l) => ({ file_id: c.id, kind: l.kind, label: l.kind === 'other' ? l.label : KINDS.find((k) => k.key === l.kind)?.label, amount: num(l.amount), tax: num(l.tax), refundable: l.refundable }))) }
  const { data: nid, error } = await db.rpc('pay_invoice_save', { p: payload })
  if (!error && (file.value.path || editId.value)) await db.rpc('pay_invoice_file', { p_id: nid as string, p_path: file.value.path, p_name: file.value.name })
  busy.value = false
  if (error) { err.value = error.message; return }
  await router.push('/payables?saved=1')
}
</script>

<style scoped>
.pyq { width: 100%; margin: 4px 0 10px }
.pycars { display: grid; grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); gap: 8px; max-height: 320px; overflow: auto }
.pycar { display: flex; gap: 10px; align-items: flex-start; padding: 10px 12px; border: 1px solid var(--line, #333); border-radius: 10px; cursor: pointer }
.pycar.on { border-color: var(--accent, #ff6a33); background: rgba(255, 106, 51, 0.08) }
.pycar span { display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere }
.pyl { display: grid; grid-template-columns: minmax(170px, 1.4fr) repeat(2, minmax(100px, 1fr)) auto auto; gap: 8px 12px; align-items: end; padding: 6px 0 }
.pychk { display: flex; align-items: center; gap: 8px; padding-bottom: 10px; white-space: nowrap }
.pyx { background: none; border: 0; cursor: pointer; font: inherit; padding: 6px 0 }
.pyfoot { display: flex; justify-content: space-between; gap: 10px; flex-wrap: wrap; align-items: center; margin-top: 6px }
.pytot { display: flex; gap: 14px; align-items: center; flex-wrap: wrap } .pytot b { font-size: 20px }
.pyok { color: var(--ok, #4fc27a) } .pybad { color: var(--bad, #ff5a4f) }
.pyact { display: flex; gap: 10px; margin: 14px 0; flex-wrap: wrap }
@media (max-width: 700px) { .pyl { grid-template-columns: 1fr 1fr } .pyl > :first-child { grid-column: 1 / -1 } }
</style>
