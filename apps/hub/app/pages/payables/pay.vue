<template>
  <div class="om nw">
    <BackLink to="/payables/payments">Payments</BackLink>
    <h1 style="margin-top: 8px">Record a payment</h1>
    <p class="sub">Start from the money we sent, then choose which invoices it pays. It stays floating until Accounts reconcile it from the bank statement.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else class="nwform" novalidate @submit.prevent="save">
      <div class="card" aria-label="The transfer">
        <h2><span class="step">1</span> The transfer</h2>
        <div class="omgrid">
          <label class="f omwide">Payee<select v-model="f.payee_id" @change="payeeChanged"><option value="" disabled>Choose the payee</option><option v-for="p in unpaid" :key="p.id" :value="p.id">{{ p.name }} · {{ p.n }} unpaid invoice{{ p.n === 1 ? '' : 's' }}</option></select>
            <span v-if="!unpaid.length" class="muted small">No payee has an unpaid invoice.</span></label>
          <label class="f">Amount we sent (¥)<span class="pycur"><i>¥</i><NumInput :model-value="numOrNull(f.amount)" @update:model-value="f.amount = str($event)" /></span></label>
          <label class="f">Bank charge (optional)<span class="pycur"><i>¥</i><NumInput :model-value="numOrNull(f.fee)" @update:model-value="f.fee = str($event)" /></span><span v-if="usualFee" class="muted small">{{ feeNum === usualFee ? 'Filled in for this bank account. Change it if the slip shows another.' : 'This account usually charges ' + yen(usualFee) + '.' }}</span></label>
          <label class="f">Date we transferred<input v-model="f.paid_on" type="date" :max="today" /></label>
          <label class="f">Sent from (our bank account)<select v-model="f.bank_account_id"><option v-for="b in banks" :key="b.id" :value="b.id">{{ b.nickname }} · {{ b.account_no }}{{ b.is_default ? ' (default)' : '' }}</option></select></label>
          <label class="f">Reference on the slip (optional)<input v-model="f.reference" placeholder="e.g. 受付番号" /></label>
          <label class="f">Note (optional)<input v-model="f.note" /></label>
          <div class="f omwide">Transfer slip (PDF or picture)
            <FileDrop accept="application/pdf,image/*" :disabled="up" :model-value="f.slip_path ? ({ name: f.slip_name } as File) : null" aria-label="Transfer slip" @change="pickSlip" />
            <span v-if="up" class="muted small">Uploading ...</span></div>
        </div>
      </div>

      <div class="card" aria-label="Invoices">
        <div class="nwhead">
          <h2><span class="step">2</span> What does it pay?</h2>
          <button v-if="openInv.length" type="button" class="btn ghost sm" @click="fillOldest">Fill oldest due first</button>
        </div>
        <p v-if="!f.payee_id" class="muted">Choose the payee first.</p>
        <p v-else-if="!openInv.length" class="muted">This payee has no invoice with money left to pay. Key the invoice in first.</p>
        <template v-else>
          <p class="muted small">Tick what the money pays. The amount fills in and you can change it.</p>
          <div v-for="i in openInv" :key="i.id" class="nwinv">
            <div class="nwinvh">
              <span class="nwwhat"><b>Invoice {{ i.invoice_no || i.no }}<template v-if="i.venue"> · {{ i.venue }}</template></b><span class="muted small">{{ i.cars || 'No car on this invoice' }}</span></span>
              <span class="nwstat small"><span class="muted">Still to pay</span> <b :class="{ bad: i.late_days > 0 }">{{ yen(i.owed) }}</b><span v-if="i.late_days > 0" class="chip bad">{{ i.late_days }} days late</span></span>
            </div>
            <div class="nwrow" :class="{ on: i.id in alloc }">
              <input :id="'pay-' + i.id" type="checkbox" :checked="i.id in alloc" @change="tick(i)" />
              <label :for="'pay-' + i.id" class="nwwhat"><b>Invoice total</b><span class="muted small">{{ i.due_date ? 'due ' + omDay(i.due_date) : 'no due date' }} · open {{ yen(i.owed) }}</span></label>
              <span class="pycur"><i>¥</i><NumInput class="pyin" :disabled="!(i.id in alloc)" :model-value="numOrNull(alloc[i.id])" :aria-label="'Amount paid on ' + (i.invoice_no || i.no)" @update:model-value="alloc[i.id] = str($event)" /></span>
            </div>
            <div class="pyto">
              <p v-if="!sendTo(i).length" class="bad small">No account saved for {{ i.venue || 'this payee' }}. Use the one printed on the invoice, and add it on <NuxtLink to="/payables/payees" class="ac">Payees</NuxtLink>.</p>
              <p v-for="b in sendTo(i)" :key="b.id" class="small"><span class="muted">Send it to:</span> {{ [b.bank_name, b.branch, b.account_type, b.account_no].filter(Boolean).join(' · ') }} · {{ b.account_name }}<span v-if="sendTo(i).length > 1" class="muted"> ({{ b.purpose }})</span></p>
            </div>
          </div>
          <p v-if="twoAccounts" class="warnc small">These invoices go to different accounts: make a separate transfer for each.</p>
        </template>
      </div>

      <div class="card nwsum" :class="{ over: diff < 0 }">
        <div class="omkv"><span>Transfer</span><b>{{ yen(amountNum) }}</b></div>
        <div class="omkv"><span>Paid on invoices</span><b>{{ yen(allocTotal) }}</b></div>
        <div class="omkv total"><span>{{ diff < 0 ? 'Over the transfer by' : diff > 0 ? 'Not yet on an invoice' : 'Matches the slip' }}</span><b :class="diff < 0 ? 'bad' : diff > 0 ? 'warnc' : 'good'">{{ yen(Math.abs(diff)) }}</b></div>
        <p v-if="diff !== 0 && allocTotal > 0" class="muted small">The invoices must add up to the amount we sent before it can be saved.</p>
        <p v-if="feeNum" class="muted small">With the bank charge {{ yen(feeNum) }}, {{ yen(amountNum + feeNum) }} leaves the account.</p>
        <div class="omrow omactions"><button class="btn omb" :disabled="busy || up">{{ busy ? 'Saving ...' : 'Save the payment' }}</button><NuxtLink to="/payables/payments" class="btn ghost omb">Cancel</NuxtLink></div>
      </div>
    </form>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
import { payFilePut } from '../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const num = (x: unknown) => Math.round(Number(String(x ?? '').replace(/[, ]/g, '')) || 0)
const today = new Date().toISOString().slice(0, 10)
// the boxes show thousands commas while typing (NumInput); the page keeps the digits as text
const numOrNull = (x: unknown) => (String(x ?? '') === '' ? null : num(x))
const str = (v: number | null) => (v == null ? '' : String(v))
const loading = ref(true), err = ref(''), busy = ref(false), up = ref(false)
const payeeOpts = ref<any[]>([]), allInv = ref<Record<string, any[]>>({}), banks = ref<any[]>([])
const f = ref<any>({ payee_id: '', bank_account_id: '', paid_on: today, amount: '', fee: '', reference: '', slip_path: '', slip_name: '', note: '' })
const alloc = ref<Record<string, string>>({})
const saved = ref<any[]>([])      // payees with their venues and bank accounts
const supplier = computed(() => saved.value.find((x) => x.id === f.value.payee_id) || null)
function sendTo(i: any): any[] {
  const p = supplier.value; if (!p) return []
  const id = (p.venues || []).find((v: any) => v.name === i.venue)?.id
  const active = (p.banks || []).filter((b: any) => b.active)
  const own = active.filter((b: any) => id && b.venue_id === id)
  return own.length ? own : active.filter((b: any) => !b.venue_id)
}
const twoAccounts = computed(() => new Set(openInv.value.filter((i) => i.id in alloc.value).map((i) => sendTo(i).map((b) => b.account_no).join(',') || i.venue)).size > 1)
const openInv = computed(() => (allInv.value[f.value.payee_id] || []).filter((i) => Number(i.owed) > 0))
const unpaid = computed(() => payeeOpts.value.map((p) => ({ ...p, n: p.invoices.filter((i: any) => Number(i.owed) > 0).length })).filter((p) => p.n))
const allocTotal = computed(() => Object.values(alloc.value).reduce((a, v) => a + num(v), 0))
const amountNum = computed(() => num(f.value.amount)), feeNum = computed(() => num(f.value.fee))
const diff = computed(() => amountNum.value - allocTotal.value)
// the bank charge saved on the bank account we send from (Company profile), filled in when the account is chosen
const usualFee = computed(() => Number(banks.value.find((x) => x.id === f.value.bank_account_id)?.fee_jpy) || 0)
watch(() => f.value.bank_account_id, () => { f.value.fee = usualFee.value ? String(usualFee.value) : '' })
// oldest due first, up to the amount sent (or everything, when no amount is typed yet: it is then filled in)
function fillOldest() {
  let room = amountNum.value > 0 ? amountNum.value : Infinity
  const a: Record<string, string> = {}
  for (const i of [...openInv.value].sort((x, y) => String(x.due_date || '9999').localeCompare(String(y.due_date || '9999')))) {
    if (room <= 0) break
    const take = Math.min(Math.round(Number(i.owed)), room); a[i.id] = String(take); room -= take
  }
  alloc.value = a
  if (!(amountNum.value > 0)) f.value.amount = String(Object.values(a).reduce((t, v) => t + num(v), 0))
}
function payeeChanged() { alloc.value = {} }
function tick(i: any) { const a = { ...alloc.value }; if (i.id in a) delete a[i.id]; else a[i.id] = String(Math.round(Number(i.owed))); alloc.value = a }
async function pickSlip(e: Event) {
  const file = (e.target as HTMLInputElement).files?.[0]; if (!file) return
  up.value = true; err.value = ''
  try { f.value.slip_path = await payFilePut(db, file, file.name); f.value.slip_name = file.name } catch (x: any) { err.value = x.message; f.value.slip_path = ''; f.value.slip_name = '' }
  up.value = false
}
onMounted(async () => {
  const [l, b, y] = await Promise.all([db.rpc('pay_list'), db.rpc('bank_accounts_list'), db.rpc('pay_payees_list')])
  saved.value = (y.data as any[]) || []
  loading.value = false
  const e = l.error || b.error
  if (e) { err.value = /pay_list|bank_accounts_list/.test(e.message) ? 'Run supabase/migrations/143_purchase_invoices.sql and 144_payments_out.sql in the Supabase SQL Editor first.' : e.message; return }
  const ps = ((l.data as any).payees || []) as any[]
  payeeOpts.value = ps; allInv.value = Object.fromEntries(ps.map((p) => [p.id, p.invoices]))
  banks.value = ((b.data as any[]) || []).filter((x) => x.active)
  const def = banks.value.find((x) => x.is_default) || banks.value[0]; if (def) f.value.bank_account_id = def.id
  const inv = String(route.query.invoice || '')
  if (inv) { const p = ps.find((x) => x.invoices.some((i: any) => i.id === inv)); if (p) { f.value.payee_id = p.id; const i = p.invoices.find((x: any) => x.id === inv); if (i && Number(i.owed) > 0) { alloc.value = { [i.id]: String(Math.round(Number(i.owed))) }; f.value.amount = String(Math.round(Number(i.owed))) } } }
})
async function save() {
  err.value = ''; busy.value = true
  const { error } = await db.rpc('pay_payment_record', { p: { ...f.value, amount: amountNum.value, fee: feeNum.value, lines: Object.entries(alloc.value).map(([invoice_id, a]) => ({ invoice_id, amount: num(a) })) } })
  busy.value = false
  if (error) { err.value = error.message; return }
  await router.push('/payables/payments?paid=1')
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
.nwhead { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap }
.nwinv { border-top: 1px solid var(--line); margin-top: 12px; padding-top: 10px }
.nwinvh { display: flex; justify-content: space-between; align-items: baseline; gap: 10px; flex-wrap: wrap }
.nwstat { display: flex; gap: 8px; align-items: center; flex-wrap: wrap }
.nwrow { display: grid; grid-template-columns: 24px minmax(0, 1fr) 170px; gap: 12px; align-items: center; padding: 10px 12px; border: 1px solid var(--line); border-radius: 10px; margin-top: 8px }
.nwrow.on { border-color: var(--ac); background: rgba(255, 107, 53, .07) }
.nwrow input[type=checkbox] { width: 18px; height: 18px; margin: 0 }
.nwrow label { margin: 0; cursor: pointer }
.pycur { position: relative; display: block }
.pycur i { position: absolute; left: 12px; top: 50%; transform: translateY(-50%); font-style: normal; color: var(--mu); pointer-events: none }
.pycur input { width: 100%; min-width: 0; padding-left: 28px !important }
.pyto p { margin: 8px 0 0; overflow-wrap: anywhere }
.nwsum.over { border-color: var(--bad) }
@media (max-width: 760px) { .nwrow { grid-template-columns: 24px minmax(0, 1fr) } .nwrow > :last-child { grid-column: 2 } .nwsum { position: static } }
</style>
