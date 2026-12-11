<template>
  <div class="om">
    <BackLink to="/settlement">Settlement</BackLink>
    <div v-if="err" class="err" role="alert" style="margin: 10px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="o">
      <h1 style="margin-top: 8px">{{ o.party_name }} · {{ o.no }}</h1>
      <p class="sub">{{ o.car }}<template v-if="o.invoice_no"> · invoice {{ o.invoice_no }}</template> · <NuxtLink :to="'/money/' + o.id" class="ac">Open the invoice</NuxtLink></p>
      <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>

      <div class="grid">
        <div>
          <div class="card" aria-label="What is due">
            <h2>What is due</h2>
            <div class="omkv"><span>Invoice total</span><b>{{ money(c.total) }}</b></div>
            <div v-if="split" class="omkv"><span>{{ split.full ? 'Payment 100%' : 'Deposit ' + split.pct + '%' }}<template v-if="o.deposit_due">, due {{ omDay(o.deposit_due) }}</template></span><b :class="split.depLate ? 'bad' : split.depLeft <= 0 ? 'good' : ''">{{ money(split.depAmt) }}</b></div>
            <div v-if="split && !split.full" class="omkv"><span>Balance {{ 100 - split.pct }}%<template v-if="o.balance_due">, due {{ omDay(o.balance_due) }}</template></span><b :class="split.balLate ? 'bad' : split.balLeft <= 0 ? 'good' : ''">{{ money(split.balAmt) }}</b></div>
            <div class="omkv good"><span>Cleared in the Japan account</span><b>{{ money(c.net) }}</b></div>
            <div class="omkv warnc"><span>Floating (sent, not cleared yet)</span><b>{{ money(c.waiting) }}</b></div>
            <div class="omkv total"><span>Still to receive</span><b :class="{ bad: c.late_days }">{{ money(c.outstanding) }}</b></div>
            <p class="muted small">Floating money is already counted in what is still to receive until Accounts confirm that it cleared.</p>
          </div>

          <form v-if="o.status === 'open'" class="card" aria-label="Record a dealer transfer" @submit.prevent="save">
            <h2>{{ pf.payment_id ? 'Check the dealer’s slip' : 'Record a dealer transfer' }}</h2>
            <p class="muted small">The dealer says they sent the money. Keep their transfer slip here as proof. It stays floating until Accounts confirm it reached our account.</p>
            <div class="omgrid">
              <label class="f">For<select v-model="pf.kind"><option v-for="k in kinds" :key="k" :value="k">{{ omWhat[k] }}</option></select></label>
              <label class="f">{{ others.length ? "Amount for this invoice (¥)" : "Amount the dealer sent (¥)" }}<OmNum v-model="pf.amount" pre="¥" required /></label>
              <label class="f">Date the dealer transferred<input v-model="pf.transfer_on" type="date" :max="today" required /></label>
              <label class="f">Dealer’s reference (optional)<input v-model="pf.bank_ref" /></label>
              <label class="f">Amount paid in {{ curCode }} (optional)<OmNum v-model="pf.sent_amount" :pre="curCode" /></label>
              <label class="f">Note (optional)<input v-model="pf.note" /></label>
              <label class="f omwide">Transfer slip (PDF or picture)<FileDrop v-model="file" accept="application/pdf,image/*" clearable /><span v-if="pf.payment_id && pf.has_slip" class="muted small">The dealer’s slip is already kept. Choose a file only to replace it.</span></label>
            </div>
            <div v-if="others.length" class="also">
              <h3>Same transfer also pays other invoices (optional)</h3>
              <p class="muted small">If the dealer paid this late and added another invoice in the same transfer, type the amount against that invoice. One slip and one reference cover them all. Leave blank for invoices not in this transfer.</p>
              <div v-for="x in others" :key="x.id" class="alsorow">
                <span class="who"><b>{{ x.no }}</b><span class="muted small">{{ x.car }} · still to receive {{ money(x.outstanding) }}<template v-if="x.late_days"> · {{ x.late_days }} days late</template></span></span>
                <select v-model="alsoKind[x.id]" aria-label="For"><option v-for="k in kinds" :key="k" :value="k">{{ omWhat[k] }}</option></select>
                <OmNum v-model="alsoAmt[x.id]" pre="¥" />
              </div>
              <p v-if="alsoSum > 0" class="small"><b>Whole transfer: {{ money(Number(pf.amount || 0) + alsoSum) }}</b></p>
            </div>
            <div v-if="formErr" class="err" style="margin-bottom: 8px">{{ formErr }}</div>
            <div class="omrow omactions"><button class="btn omb" :disabled="busy">Save the transfer</button><button v-if="pf.payment_id" type="button" class="btn ghost omb" @click="reset">Cancel</button></div>
          </form>
        </div>

        <div class="card" aria-label="Payments">
          <h2>Payments</h2>
          <p v-if="!payments.length" class="muted small">Nothing recorded yet.</p>
          <div v-for="p in payments" :key="p.id" class="pay" :class="{ voided: p.status === 'void' }">
            <div class="top">
              <b>{{ omWhat[p.kind] }} {{ money(p.amount) }}</b>
              <span v-if="p.status === 'confirmed'" class="chip ok">Cleared</span>
              <span v-else-if="p.status === 'recorded'" class="chip warn">Floating</span>
              <span v-else-if="p.status === 'waiting'" class="chip ac">Slip from the dealer</span>
              <span v-else class="chip">Void</span>
            </div>
            <div class="dates muted small">
              <span>Dealer transferred {{ omDay(p.transfer_on || p.paid_on) }}</span>
              <span v-if="p.status === 'confirmed'">Cleared {{ omDay(p.cleared_on || p.paid_on) }}<template v-if="p.receipt_no"> · {{ p.receipt_no }}</template></span>
              <span v-else-if="p.status !== 'void'">Not cleared yet</span>
              <span v-if="p.bank_ref">Ref {{ p.bank_ref }}</span>
              <span v-if="x(p).sent_amount">{{ x(p).sent_currency || '' }} {{ Number(x(p).sent_amount).toLocaleString('en-US') }} sent</span>
              <span v-else-if="x(p).sent_currency">Paid in {{ x(p).sent_currency }}</span>
              <span v-else-if="p.sent_myr">RM{{ p.sent_myr }} sent</span>
              <span v-if="p.status === 'void' && p.void_reason">Void: {{ p.void_reason }}</span>
            </div>
            <div v-if="(x(p).with || []).length" class="muted small withs">Same transfer also paid: <template v-for="(w, i) in x(p).with" :key="w.order_id"><NuxtLink :to="'/settlement/' + w.order_id" class="ac">{{ w.no }}</NuxtLink> {{ omWhat[w.kind] }} {{ money(w.amount) }}<template v-if="i < x(p).with.length - 1">, </template></template></div>
            <div class="omrow">
              <button v-if="p.slip_path" type="button" class="btn ghost sm omb" @click="view(p.slip_path)">View slip</button>
              <button v-if="p.status === 'waiting'" type="button" class="btn sm omb" @click="check(p)">Check and record</button>
              <button v-if="p.status === 'confirmed'" type="button" class="btn ghost sm omb" @click="receipt = p">Receipt</button>
              <button v-if="p.status !== 'void' && (p.status !== 'confirmed' || isAdmin)" type="button" class="btn ghost sm omb" @click="voidIt(p)">Void</button>
            </div>
          </div>
        </div>
      </div>
      <MoneyReceipt v-if="receipt" :order="o" :pay="receipt" :outstanding="c.outstanding" :account="null" :phone="o.party_phone" @close="receipt = null" />
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omToday, omWhat, omUpload, omOpenFile } from '../../../../../packages/base/app/utils/orderMoney'
const route = useRoute()
const id = String(route.params.id)
const db = useDb()
const { isAdmin } = useAuth()
const d = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false), formErr = ref(''), file = ref<File | null>(null), receipt = ref<any>(null)
const o = computed(() => d.value?.order), c = computed(() => d.value?.calc), payments = computed<any[]>(() => d.value?.payments || [])
const today = computed(() => d.value?.today || omToday())
const money = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const kinds = ['deposit', 'balance', 'other']
const blank = () => ({ sent_amount: '' as number | '', payment_id: '', has_slip: false, kind: c.value?.next_what === 'balance' ? 'balance' : 'deposit', amount: (c.value?.next_amount as number) || ('' as number | ''), transfer_on: today.value, bank_ref: '', note: '' })
const pf = ref<any>(blank())
const curCode = ref('MYR')   // the dealer's currency, from the country set on the AP holder
const extra = ref<Record<string, any>>({})
const x = (p: any) => extra.value[p.id] || {}
const others = ref<any[]>([]), alsoAmt = reactive<Record<string, number | ''>>({}), alsoKind = reactive<Record<string, string>>({})
const alsoSum = computed(() => others.value.reduce((a, y) => a + (Number(alsoAmt[y.id]) || 0), 0))
const reset = () => { pf.value = blank(); file.value = null; formErr.value = '' }

// the deposit and the balance as two lines (amount, due date, red when late)
const split = computed(() => {
  if (!c.value || !o.value || !(c.value.deposit > 0)) return null
  const total = Number(c.value.total), dep = Number(c.value.deposit), t = today.value, day = (x?: string | null) => String(x || '').slice(0, 10)
  const pct = o.value.dep_mode === 'percent' ? Number(o.value.dep_value) : Math.round((dep / (total || 1)) * 100)
  const depLeft = Number(c.value.deposit_left), balLeft = Math.max(Number(c.value.outstanding) - depLeft, 0)
  return { pct, full: dep >= total, depAmt: dep, balAmt: Math.max(total - dep, 0), depLeft, balLeft,
    depLate: depLeft > 0 && !!o.value.deposit_due && day(o.value.deposit_due) < t, balLate: balLeft > 0 && !!o.value.balance_due && day(o.value.balance_due) < t }
})

async function load() {
  const { data, error } = await db.rpc('money_get', { p_id: id })
  loading.value = false
  if (error) { err.value = error.message; return }
  d.value = data
  if (!pf.value.payment_id) pf.value = blank()
  const e = await db.rpc('settlement_payments', { p_order: id })
  curCode.value = (e.data as any)?.currency || 'MYR'
  extra.value = Object.fromEntries((((e.data as any)?.rows as any[]) || []).map((r) => [r.id, r]))
  const l = await db.rpc('settlement_list')
  const mine = o.value
  others.value = ((l.data as any)?.orders || []).filter((y: any) => y.id !== id && (mine.ap_id ? y.ap_id === mine.ap_id : y.party_name === mine.party_name))
  for (const y of others.value) { if (!(y.id in alsoKind)) alsoKind[y.id] = Number(y.deposit_left) > 0 ? 'deposit' : 'balance' }
}
function check(p: any) {
  formErr.value = ''; file.value = null
  pf.value = { payment_id: p.id, has_slip: !!p.slip_path, kind: p.kind === 'booking' ? 'other' : p.kind, amount: Number(p.amount), transfer_on: String(p.transfer_on || p.paid_on).slice(0, 10), bank_ref: p.bank_ref || '', note: p.note || '', sent_amount: '' }
  window.scrollTo?.({ top: 0, behavior: 'smooth' })
}
async function save() {
  busy.value = true; formErr.value = ''; msg.value = ''
  try {
    const p: Record<string, unknown> = { kind: pf.value.kind, amount: pf.value.amount, transfer_on: pf.value.transfer_on, bank_ref: pf.value.bank_ref, sent_amount: pf.value.sent_amount === '' ? null : pf.value.sent_amount, note: pf.value.note }
    const also = others.value.filter((y) => Number(alsoAmt[y.id]) > 0).map((y) => ({ order_id: y.id, kind: alsoKind[y.id], amount: Number(alsoAmt[y.id]) }))
    if (also.length) p.also = also
    if (pf.value.payment_id) p.payment_id = pf.value.payment_id
    if (file.value) p.slip_path = await omUpload(db, o.value.ap_id || 'dealer', id, file.value)
    else if (!pf.value.has_slip) throw new Error('Choose the dealer’s transfer slip (PDF or picture)')
    const { error } = await db.rpc('settlement_record', { p_order: id, p })
    if (error) throw error
    msg.value = 'Saved. The money is floating until Accounts confirm that it cleared.'
    pf.value = blank(); file.value = null
    for (const k of Object.keys(alsoAmt)) alsoAmt[k] = ''
    await load()
  } catch (e: any) { formErr.value = e.message } finally { busy.value = false }
}
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
async function voidIt(p: any) {
  const why = await askText('Why is this payment voided?', { title: 'Void payment', ok: 'Void the payment', danger: true })
  if (!why) return
  const { error } = await db.rpc('money_payment_void', { p_payment: p.id, p_reason: why })
  if (error) err.value = error.message; else { msg.value = 'Voided'; await load() }
}
onMounted(load)
</script>

<style scoped>
.grid { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 16px; align-items: start; }
.bad { color: var(--bad); } .good { color: var(--ok); } .warnc { color: var(--warn); }
.pay { border-top: 1px solid var(--line); padding: 12px 0; display: grid; gap: 6px; }
.pay:first-of-type { border-top: 0; }
.pay.voided { opacity: .55; }
.top { display: flex; gap: 8px; align-items: center; justify-content: space-between; flex-wrap: wrap; }
.top b { font-size: 16px; }
.omgrid .f { align-content: start; }
.also { border-top: 1px solid var(--line); margin-top: 14px; padding-top: 12px; margin-bottom: 12px; }
.also h3 { font-size: 14px; margin: 0 0 4px; }
.alsorow { display: grid; grid-template-columns: minmax(0, 1fr) 130px 150px; gap: 10px; align-items: center; padding: 8px 0; border-top: 1px solid var(--line); }
.who { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.withs { margin-top: 2px; }
@media (max-width: 600px) { .alsorow { grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); } .alsorow .who { grid-column: 1 / -1; } }
.dates { display: flex; flex-wrap: wrap; gap: 4px 14px; }
@media (max-width: 860px) { .grid { grid-template-columns: minmax(0, 1fr); } }
</style>
