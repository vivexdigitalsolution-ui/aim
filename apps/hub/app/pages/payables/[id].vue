<template>
  <div class="om pyd">
    <BackLink to="/payables">Payables</BackLink>
    <div v-if="err" class="err" role="alert" style="margin: 10px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <div class="pydh"><h1>{{ d.payee }} <span class="muted">· {{ d.invoice_no || d.no }}</span></h1>
        <div v-if="d.status === 'open'" class="pydb"><NuxtLink :to="'/payables/new?id=' + d.id" class="btn ghost">Edit</NuxtLink><button type="button" class="btn ghost" :disabled="busy" @click="voidIt">Void</button></div>
        <span v-else class="chip bad">Void</span></div>
      <div class="pyt3">
        <div class="card pytile"><div class="muted small">Invoice total</div><b>{{ yen(d.total) }}</b></div>
        <div class="card pytile"><div class="muted small">Still to pay</div><b>{{ d.status === 'open' ? yen(d.total) : '—' }}</b></div>
        <div class="card pytile"><div class="muted small">Due</div><b>{{ d.due_date ? omDay(d.due_date) : 'Not set' }}</b></div>
      </div>
      <p class="muted small">{{ [d.venue, 'Invoice date ' + omDay(d.invoice_date), d.sale_date ? 'Sale ' + omDay(d.sale_date) : '', d.no].filter(Boolean).join(' · ') }}<template v-if="d.note"> · {{ d.note }}</template></p>
      <div v-for="g in groups" :key="g.key" class="card pyg">
        <h2><NuxtLink v-if="g.file_id" :to="'/japan/' + g.file_id" class="ac">{{ g.car }}</NuxtLink><template v-else>Whole invoice</template> <span class="muted small">{{ g.name }} {{ g.chassis }}</span></h2>
        <div v-for="l in g.lines" :key="l.id" class="pyr2"><span>{{ l.label }}<span v-if="l.refundable" class="chip">Refundable</span></span><span class="r">{{ yen(l.amount) }}</span><span class="r muted">{{ l.tax ? 'tax ' + yen(l.tax) : '' }}</span><b class="r">{{ yen(l.amount + l.tax) }}</b></div>
        <div class="pyr2 pyt"><span>Car total</span><span /><span /><b class="r">{{ yen(g.lines.reduce((a: number, l: any) => a + l.amount + l.tax, 0)) }}</b></div>
      </div>
      <p class="muted small">Payments against this invoice, the payment slip and the invoice PDF come in the next step.</p>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const d = ref<any>(null), loading = ref(true), err = ref(''), busy = ref(false)
const groups = computed(() => { const m = new Map<string, any>(); for (const l of d.value?.lines || []) { const k = l.file_id || '_'; if (!m.has(k)) m.set(k, { key: k, file_id: l.file_id, car: l.car, name: l.car_name, chassis: l.chassis, lines: [] }); m.get(k).lines.push(l) } return [...m.values()] })
onMounted(async () => {
  const { data, error } = await db.rpc('pay_invoice_get', { p_id: String(route.params.id) })
  loading.value = false
  if (error || !data) { err.value = error?.message || 'Invoice not found'; return }
  d.value = data
})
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
.pyg { margin: 12px 0; padding: 16px }
.pyr2 { display: grid; grid-template-columns: minmax(0, 2fr) 1fr 1fr 1fr; gap: 8px; padding: 7px 0; border-top: 1px solid var(--line, #2e2e2e) } .pyr2 .r { text-align: right } .pyt { font-weight: 700 }
@media (max-width: 700px) { .pyt3 { grid-template-columns: 1fr } .pyr2 { grid-template-columns: 1fr auto auto } .pyr2 span:nth-child(3) { display: none } }
</style>
