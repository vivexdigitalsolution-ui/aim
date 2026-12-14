<template>
  <div class="om pyn">
    <BackLink to="/payables">Payables</BackLink>
    <h1>Record a payment</h1>
    <p class="sub">We sent money to a supplier. Type what the transfer slip says, upload the slip, and choose which invoices it pays. The payment stays floating until Accounts match it to the bank statement on the Bank reconciliation page.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else novalidate @submit.prevent="save">
      <div class="card" aria-label="The transfer">
        <h2>1. The transfer</h2>
        <div class="omgrid">
          <label class="f">Paid to<select v-model="f.payee_id" @change="payeeChanged"><option value="">Choose ...</option><option v-for="p in payeeOpts" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
          <label class="f">Sent from our account<select v-model="f.bank_account_id"><option value="">Choose ...</option><option v-for="b in banks" :key="b.id" :value="b.id">{{ b.nickname }} · {{ b.account_no }}</option></select></label>
          <label class="f">Date sent<input v-model="f.paid_on" type="date" :max="today" /></label>
          <label class="f">Amount on the slip ¥<input v-model="f.amount" inputmode="numeric" /></label>
          <label class="f">Bank fee ¥<input v-model="f.fee" inputmode="numeric" placeholder="0" /></label>
          <label class="f">Reference no. on the slip<input v-model="f.reference" placeholder="e.g. 受付番号" /></label>
          <label class="f omwide">Transfer slip (PDF or picture)
            <input type="file" accept="application/pdf,image/*" :disabled="up" @change="pickSlip" />
            <span v-if="up" class="muted small">Uploading ...</span><span v-else-if="f.slip_path" class="muted small">Uploaded: {{ f.slip_name }}</span></label>
          <label class="f omwide">Note<input v-model="f.note" /></label>
        </div>
      </div>
      <div class="card" aria-label="Invoices">
        <h2>2. Which invoices it pays</h2>
        <p v-if="!f.payee_id" class="muted small">Choose who was paid first.</p>
        <p v-else-if="!openInv.length" class="muted small">This payee has no invoice with money left to pay. Key the invoice in first.</p>
        <div v-for="i in openInv" :key="i.id" class="pyal" :class="{ on: i.id in alloc }">
          <label class="pyck"><input type="checkbox" :checked="i.id in alloc" @change="tick(i)" />
            <span><b>{{ i.invoice_no || i.no }}</b><span class="muted small">{{ [i.venue, i.due_date ? 'due ' + omDay(i.due_date) : 'no due date', i.cars].filter(Boolean).join(' · ') }}</span></span></label>
          <span class="muted small pyleft">Left to pay <b>{{ yen(i.owed) }}</b></span>
          <input v-if="i.id in alloc" v-model="alloc[i.id]" class="pyin" inputmode="numeric" :aria-label="'Amount paid on ' + (i.invoice_no || i.no)" />
        </div>
      </div>
      <div v-if="sendTo.length" class="card" aria-label="Their account">
        <h2>3. Send it to</h2>
        <p v-if="sendTo.length > 1" class="pybad small">These invoices are from different venues with different accounts: make a separate transfer for each.</p>
        <div v-for="g in sendTo" :key="g.venue" class="pyto">
          <b>{{ g.venue || g.payee }}</b>
          <p v-if="!g.banks.length" class="pybad small">No account saved for {{ g.venue || g.payee }}. Use the one printed on the invoice, and add it on <NuxtLink to="/payables/payees" class="ac">Payees</NuxtLink>.</p>
          <p v-for="b in g.banks" :key="b.id" class="small"><span class="muted">{{ b.purpose }}</span><br />{{ [b.bank_name, b.branch, b.account_type, b.account_no].filter(Boolean).join(' · ') }}<br /><span class="muted">{{ b.account_name }}</span></p>
        </div>
        <p class="muted small">Check it against the invoice before you send.</p>
      </div>
      <div class="card pytot"><span>Invoices add up to</span><b>{{ yen(allocTotal) }}</b>
        <span v-if="amountNum > 0" :class="amountNum === allocTotal ? 'pyok' : 'pybad'">{{ amountNum === allocTotal ? 'Matches the slip ✓' : 'The slip says ' + yen(amountNum) + ' (difference ' + yen(allocTotal - amountNum) + ')' }}</span>
        <span v-if="feeNum" class="muted small">+ bank fee {{ yen(feeNum) }} = {{ yen(amountNum + feeNum) }} leaves the account</span></div>
      <div class="pyact"><button class="btn omb" :disabled="busy || up">{{ busy ? 'Saving ...' : 'Save payment' }}</button><NuxtLink to="/payables" class="btn ghost">Cancel</NuxtLink></div>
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
const loading = ref(true), err = ref(''), busy = ref(false), up = ref(false)
const payeeOpts = ref<any[]>([]), allInv = ref<Record<string, any[]>>({}), banks = ref<any[]>([])
const f = ref<any>({ payee_id: '', bank_account_id: '', paid_on: today, amount: '', fee: '', reference: '', slip_path: '', slip_name: '', note: '' })
const alloc = ref<Record<string, string>>({})
const saved = ref<any[]>([])      // payees with their venues and bank accounts
// their account for each venue among the ticked invoices: the venue's own, else the one saved for all venues
const sendTo = computed(() => {
  const p = saved.value.find((x) => x.id === f.value.payee_id); if (!p) return []
  const names = [...new Set(openInv.value.filter((i) => i.id in alloc.value).map((i) => String(i.venue || '')))]
  return names.map((venue) => {
    const id = (p.venues || []).find((v: any) => v.name === venue)?.id
    const active = (p.banks || []).filter((b: any) => b.active)
    const own = active.filter((b: any) => id && b.venue_id === id)
    return { venue, payee: p.name, banks: own.length ? own : active.filter((b: any) => !b.venue_id) }
  })
})
const openInv = computed(() => (allInv.value[f.value.payee_id] || []).filter((i) => Number(i.owed) > 0))
const allocTotal = computed(() => Object.values(alloc.value).reduce((a, v) => a + num(v), 0))
const amountNum = computed(() => num(f.value.amount)), feeNum = computed(() => num(f.value.fee))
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
  await router.push('/payables?paid=1')
}
</script>

<style scoped>
.pyal { display: grid; grid-template-columns: minmax(0, 1fr) auto 150px; gap: 8px 14px; align-items: center; padding: 10px 12px; border: 1px solid var(--line, #333); border-radius: 10px; margin: 8px 0 }
.pyal.on { border-color: var(--accent, #ff6a33); background: rgba(255, 106, 51, 0.08) }
.pyck { display: flex; gap: 10px; align-items: flex-start; cursor: pointer } .pyck span { display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere }
.pyin { text-align: right }
.pyto { padding: 8px 0; border-top: 1px solid var(--line, #333); overflow-wrap: anywhere } .pyto p { margin: 6px 0 0 }
.pytot { display: flex; gap: 14px; align-items: center; flex-wrap: wrap } .pytot b { font-size: 20px }
.pyok { color: var(--ok, #4fc27a) } .pybad { color: var(--bad, #ff5a4f) }
.pyact { display: flex; gap: 10px; margin: 14px 0; flex-wrap: wrap }
@media (max-width: 700px) { .pyal { grid-template-columns: 1fr } .pyin { text-align: left } }
</style>
