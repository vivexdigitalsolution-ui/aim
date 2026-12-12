<template>
  <div class="om pyd">
    <BackLink to="/payables">Payables</BackLink>
    <div v-if="err" class="err" role="alert" style="margin: 10px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <div class="pydh"><h1>{{ d.payee }} <span class="muted">· {{ d.invoice_no || d.no }}</span></h1>
        <div v-if="d.status === 'open'" class="pydb"><NuxtLink v-if="owed > 0" :to="'/payables/pay?invoice=' + d.id" class="btn omb">Record payment</NuxtLink><NuxtLink v-if="!paid" :to="'/payables/new?id=' + d.id" class="btn ghost">Edit</NuxtLink><button v-if="!paid" type="button" class="btn ghost" :disabled="busy" @click="voidIt">Void</button></div>
        <span v-else class="chip bad">Void</span></div>
      <div class="pyt3">
        <div class="card pytile"><div class="muted small">Invoice total</div><b>{{ yen(d.total) }}</b></div>
        <div class="card pytile"><div class="muted small">Still to pay</div><b>{{ d.status === 'open' ? yen(owed) : '—' }}</b><span v-if="d.floating > 0" class="muted small">{{ yen(d.floating) }} sent, not cleared in the bank yet</span></div>
        <div class="card pytile"><div class="muted small">Due</div><b>{{ d.due_date ? omDay(d.due_date) : 'Not set' }}</b></div>
      </div>
      <p v-if="d.file_path" class="muted small"><button type="button" class="ac pylk" @click="openFile(d.file_path)">Open the invoice file: {{ d.file_name || 'invoice' }}</button></p>
      <p class="muted small">{{ [d.venue, 'Invoice date ' + omDay(d.invoice_date), d.sale_date ? 'Sale ' + omDay(d.sale_date) : '', d.no].filter(Boolean).join(' · ') }}<template v-if="d.note"> · {{ d.note }}</template></p>
      <div v-for="g in groups" :key="g.key" class="card pyg">
        <h2><NuxtLink v-if="g.file_id" :to="'/japan/' + g.file_id" class="ac">{{ g.car }}</NuxtLink><template v-else>Whole invoice</template> <span class="muted small">{{ g.name }} {{ g.chassis }}</span></h2>
        <div v-for="l in g.lines" :key="l.id" class="pyr2"><span>{{ l.label }}<span v-if="l.refundable" class="chip">Refundable</span></span><span class="r">{{ yen(l.amount) }}</span><span class="r muted">{{ l.tax ? 'tax ' + yen(l.tax) : '' }}</span><b class="r">{{ yen(l.amount + l.tax) }}</b></div>
        <div class="pyr2 pyt"><span>Car total</span><span /><span /><b class="r">{{ yen(g.lines.reduce((a: number, l: any) => a + l.amount + l.tax, 0)) }}</b></div>
      </div>
      <div class="card pyg"><h2>Payments</h2>
        <p v-if="!pays.length" class="muted small">No payment recorded yet.</p>
        <div v-for="x in pays" :key="x.id" class="pypay">
          <span><b>{{ yen(x.this) }}</b><span class="muted small"> of {{ yen(x.amount) }} · sent {{ omDay(x.paid_on) }} · {{ x.bank }}{{ x.reference ? ' · ref ' + x.reference : '' }}</span></span>
          <span class="chip" :class="x.status === 'cleared' ? 'ok' : 'warn'">{{ x.status === 'cleared' ? 'Cleared ' + omDay(x.cleared_on) : 'Floating: waiting for the bank' }}</span>
          <button v-if="x.slip_path" type="button" class="ac small pylk" @click="openFile(x.slip_path)">Slip</button>
          <button v-if="x.status === 'recorded'" type="button" class="ac small pylk" :disabled="busy" @click="voidPay(x)">Void</button>
        </div></div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
import { payFileOpen } from '../../../../../packages/base/app/utils/payFile'
const d = ref<any>(null), pays = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(false)
const groups = computed(() => { const m = new Map<string, any>(); for (const l of d.value?.lines || []) { const k = l.file_id || '_'; if (!m.has(k)) m.set(k, { key: k, file_id: l.file_id, car: l.car, name: l.car_name, chassis: l.chassis, lines: [] }); m.get(k).lines.push(l) } return [...m.values()] })
const paid = computed(() => Number(d.value?.cleared || 0) + Number(d.value?.floating || 0) > 0)
const owed = computed(() => Number(d.value?.total || 0) - Number(d.value?.cleared || 0) - Number(d.value?.floating || 0))
async function load() {
  const { data, error } = await db.rpc('pay_invoice_get', { p_id: String(route.params.id) })
  loading.value = false
  if (error || !data) { err.value = error?.message || 'Invoice not found'; return }
  d.value = data
  const r = await db.rpc('pay_payments_list', { p_invoice: String(route.params.id) })
  pays.value = r.error ? [] : (r.data as any[]) || []
}
onMounted(load)
async function openFile(path: string) { try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
async function voidPay(x: any) {
  if (!(await askYes('Void this payment? The invoice goes back to still to pay.', { ok: 'Void payment', danger: true }))) return
  busy.value = true; err.value = ''
  const { error } = await db.rpc('pay_payment_void', { p_id: x.id })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load()
}
async function voidIt() {
  if (!(await askYes('Void this invoice? Its cost lines are removed from the cars. This cannot be undone.', { ok: 'Void invoice', danger: true }))) return
  busy.value = true
  const { error } = await db.rpc('pay_invoice_void', { p_id: d.value.id })
  busy.value = false
  if (error) { err.value = error.message; return }
  await router.push('/payables')
}
</script>

<style scoped>
.pydh { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap } .pydb { display: flex; gap: 10px }
.pyt3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; margin: 12px 0 }
.pytile { padding: 14px } .pytile b { display: block; font-size: 22px; margin-top: 6px }
.pylk { background: none; border: 0; cursor: pointer; font: inherit; padding: 2px 0 }
.pypay { display: flex; gap: 12px; align-items: center; flex-wrap: wrap; padding: 8px 0; border-top: 1px solid var(--line, #2e2e2e) }
.pyg { margin: 12px 0; padding: 16px }
.pyr2 { display: grid; grid-template-columns: minmax(0, 2fr) 1fr 1fr 1fr; gap: 8px; padding: 7px 0; border-top: 1px solid var(--line, #2e2e2e) } .pyr2 .r { text-align: right } .pyt { font-weight: 700 }
@media (max-width: 700px) { .pyt3 { grid-template-columns: 1fr } .pyr2 { grid-template-columns: 1fr auto auto } .pyr2 span:nth-child(3) { display: none } }
</style>
