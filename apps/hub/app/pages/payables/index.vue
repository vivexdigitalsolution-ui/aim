<template>
  <div class="om pyl">
    <div class="pyhead"><h1>Payables</h1><div class="pyhb"><NuxtLink to="/payables/payees" class="btn ghost">Payees</NuxtLink><NuxtLink to="/payables/pay" class="btn ghost">Record payment</NuxtLink><NuxtLink to="/payables/new" class="btn omb">+ Key in purchase invoice</NuxtLink></div></div>
    <p class="sub">Invoices suppliers send us: auction houses, shipping, insurance, transport. Key in each invoice with the cars it covers; the due date comes from the payee's term. Payments and bank matching come next.</p>
    <div v-if="route.query.paid" class="okmsg" role="status" style="margin-bottom: 10px">Payment recorded. It is floating until Accounts match it to the bank statement.</div>
    <div v-if="route.query.saved" class="okmsg" role="status" style="margin-bottom: 10px">Purchase invoice saved. Its lines are now confirmed costs on the cars.</div>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="pyt4">
        <div class="card pytile"><div class="muted small">We still owe</div><b>{{ yen(sum.owed) }}</b></div>
        <div class="card pytile"><div class="muted small">Paid, not cleared in bank</div><b :class="{ pywarn: sum.float > 0 }">{{ yen(sum.float) }}</b></div>
        <div class="card pytile"><div class="muted small">Due in the next 7 days</div><b>{{ yen(sum.week) }}</b></div>
        <div class="card pytile"><div class="muted small">Overdue</div><b :class="{ pybad: sum.late > 0 }">{{ yen(sum.late) }}</b></div>
        <div class="card pytile"><div class="muted small">Cars waiting for an invoice</div><b :class="{ pywarn: awaiting.length }">{{ awaiting.length }}</b></div>
      </div>
      <div class="pytabs" role="tablist" aria-label="View">
        <button type="button" role="tab" :class="{ on: tab === 'payee' }" :aria-selected="tab === 'payee'" @click="tab = 'payee'">By payee</button>
        <button type="button" role="tab" :class="{ on: tab === 'await' }" :aria-selected="tab === 'await'" @click="tab = 'await'">Awaiting invoice · {{ awaiting.length }}</button>
        <button type="button" role="tab" :class="{ on: tab === 'due' }" :aria-selected="tab === 'due'" @click="tab = 'due'">Due this week · {{ dueSoon.length }}</button>
        <button type="button" role="tab" :class="{ on: tab === 'car' }" :aria-selected="tab === 'car'" @click="openCars">By car</button>
        <button type="button" role="tab" :class="{ on: tab === 'paid' }" :aria-selected="tab === 'paid'" @click="tab = 'paid'">Paid · {{ paidInv.length }}</button>
      </div>
      <template v-if="tab === 'payee'">
        <p v-if="!owing.length" class="card muted">{{ payees.length ? 'Nothing is owed. Every invoice is paid.' : 'No purchase invoices yet.' }} Press "Key in purchase invoice" when a supplier's invoice arrives.</p>
        <div v-for="p in owing" :key="p.id" class="card pyp">
          <div class="pypt"><NuxtLink :to="'/payables/payee/' + p.id" class="pyname">{{ p.name }}</NuxtLink><span class="chip">{{ kindLabel(p.kind) }}</span><span class="muted small pyterm">{{ termText(p) }}</span>
            <span class="pyamt"><span class="muted small">Still to pay</span><b :class="{ pybad: p.late > 0 }">{{ yen(p.owed) }}</b></span></div>
          <NuxtLink v-for="i in p.invoices.filter((x: any) => x.owed > 0)" :key="i.id" :to="'/payables/' + i.id" class="pyr">
            <span class="pyc1"><b>{{ i.invoice_no || i.no }}</b><span class="muted small">{{ i.venue || '' }}{{ i.venue ? ' · ' : '' }}{{ day(i.invoice_date) }}</span></span>
            <span class="pyc2" data-l="Cars">{{ i.cars || 'No car on this invoice' }}</span>
            <span class="pyc3" data-l="Due">{{ i.due_date ? day(i.due_date) : 'No due date' }}</span>
            <span class="pyc4" data-l="Still to pay"><b>{{ yen(i.owed) }}</b><span class="muted small">of {{ yen(i.total) }}</span></span>
            <span class="pyc5"><span v-if="i.late_days > 0" class="chip bad">{{ i.late_days }} days late</span><span v-if="i.floating > 0" class="chip warn">Floating {{ yen(i.floating) }}</span><span v-if="i.owed <= 0" class="chip ok">Paid</span></span>
          </NuxtLink>
        </div>
      </template>
      <template v-else-if="tab === 'await'">
        <p v-if="!awaiting.length" class="card muted">Every won car has a purchase invoice.</p>
        <p v-else class="muted small">Won cars with no purchase invoice keyed in yet. Open one to key in the invoice for it.</p>
        <NuxtLink v-for="c in awaiting" :key="c.id" :to="'/payables/new?car=' + c.id" class="card pyaw">
          <span class="pyc1"><b>{{ c.no }} · {{ c.car }}</b><span class="muted small">{{ c.chassis || '' }}</span></span>
          <span class="pyc2" data-l="Auction">{{ [c.house, c.lot_no ? 'lot ' + c.lot_no : ''].filter(Boolean).join(' · ') || '—' }}</span>
          <span class="pyc3" data-l="Sale date">{{ c.sale_date ? day(c.sale_date) : '—' }}</span>
          <span class="pyc4" data-l="Won price"><b>{{ c.won_price ? yen(c.won_price) : '—' }}</b></span>
          <span class="ac small">Key in →</span>
        </NuxtLink>
      </template>
      <template v-else-if="tab === 'car'">
        <p v-if="cars === null" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</p>
        <p v-else-if="!cars.length" class="card muted">No car has a purchase invoice yet.</p>
        <div v-for="c in cars || []" :key="c.id" class="card pyp">
          <div class="pypt"><NuxtLink :to="'/japan/' + c.id" class="pyname">{{ c.no }} · {{ c.car }}</NuxtLink><span class="muted small">{{ c.chassis }}</span>
            <span class="pyamt"><span class="muted small">Still to pay of {{ yen(c.invoiced) }}</span><b :class="{ pybad: c.owed > 0 && c.invoices.some((i: any) => i.due_date && i.due_date < todayStr && !i.paid) }">{{ yen(c.owed) }}</b></span></div>
          <NuxtLink v-for="i in c.invoices" :key="i.id" :to="'/payables/' + i.id" class="pyr">
            <span class="pyc1"><b>{{ i.payee }}</b><span class="muted small">{{ i.invoice_no || i.no }}</span></span><span class="pyc2" /><span class="pyc3">{{ i.due_date ? day(i.due_date) : '—' }}</span>
            <span class="pyc4"><b>{{ yen(i.car_total) }}</b></span><span class="pyc5"><span v-if="i.paid" class="chip ok">Paid</span></span></NuxtLink>
        </div>
      </template>
      <template v-else-if="tab === 'paid'">
        <p v-if="!paidInv.length" class="card muted">No invoice is fully paid yet.</p>
        <NuxtLink v-for="i in paidInv" :key="i.id" :to="'/payables/' + i.id" class="card pyaw">
          <span class="pyc1"><b>{{ i.payee }}</b><span class="muted small">{{ i.invoice_no || i.no }}</span></span>
          <span class="pyc2" data-l="Cars">{{ i.cars || '—' }}</span>
          <span class="pyc3" data-l="Due">{{ i.due_date ? day(i.due_date) : '—' }}</span>
          <span class="pyc4" data-l="Total"><b>{{ yen(i.total) }}</b></span>
          <span class="pyc5"><span class="chip ok">Paid</span></span>
        </NuxtLink>
      </template>
      <template v-else>
        <p v-if="!dueSoon.length" class="card muted">Nothing is due in the next 7 days, and nothing is overdue.</p>
        <NuxtLink v-for="i in dueSoon" :key="i.id" :to="'/payables/' + i.id" class="card pyaw">
          <span class="pyc1"><b>{{ i.payee }}</b><span class="muted small">{{ i.invoice_no || i.no }}</span></span>
          <span class="pyc2" data-l="Cars">{{ i.cars || '—' }}</span>
          <span class="pyc3" data-l="Due">{{ day(i.due_date) }}</span>
          <span class="pyc4" data-l="Still to pay"><b :class="{ pybad: i.late_days > 0 }">{{ yen(i.owed) }}</b></span>
          <span class="pyc5"><span v-if="i.late_days > 0" class="chip bad">{{ i.late_days }} days late</span></span>
        </NuxtLink>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const route = useRoute()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const day = (d: string) => omDay(d)
const KIND: Record<string, string> = { auction: 'Auction house', platform: 'Auction platform', freight: 'Freight', insurance: 'Insurance', transport: 'Inland transport', other: 'Other' }
const kindLabel = (k: string) => KIND[k] || k
const termText = (x: any) => !x.term_kind ? 'Term not set' : x.term_kind === 'days_after_sale' ? x.term_days + ' days after the sale' : x.term_kind === 'days_after_invoice' ? x.term_days + ' days after the invoice' : x.term_kind === 'end_of_month' ? 'End of the month' : x.term_kind === 'prepaid' ? 'Prepaid' : 'Date on the invoice'
const payees = ref<any[]>([]), awaiting = ref<any[]>([]), loading = ref(true), err = ref(''), tab = ref('payee')
const today = new Date(); today.setHours(0, 0, 0, 0)
const owing = computed(() => payees.value.filter((p) => p.invoices.some((i: any) => i.owed > 0)))
const paidInv = computed(() => payees.value.flatMap((p) => p.invoices.map((i: any) => ({ ...i, payee: p.name }))).filter((i: any) => i.owed <= 0))
const todayStr = new Date().toISOString().slice(0, 10)
const cars = ref<any[] | null>(null)
async function openCars() { tab.value = 'car'; if (cars.value === null) { const r = await db.rpc('pay_by_car'); if (r.error) err.value = r.error.message; else cars.value = (r.data as any[]) || [] } }
const dueSoon = computed(() => payees.value.flatMap((p) => p.invoices.map((i: any) => ({ ...i, payee: p.name }))).filter((i: any) => i.owed > 0 && i.due_date && new Date(i.due_date + 'T00:00:00').getTime() <= today.getTime() + 7 * 86400000).sort((a: any, b: any) => a.due_date.localeCompare(b.due_date)))
const sum = computed(() => ({ float: payees.value.reduce((a, p) => a + Number(p.floating || 0), 0), owed: payees.value.reduce((a, p) => a + Number(p.owed), 0), week: dueSoon.value.filter((i: any) => i.late_days <= 0).reduce((a: number, i: any) => a + Number(i.owed), 0), late: payees.value.flatMap((p) => p.invoices).filter((i: any) => i.late_days > 0).reduce((a: number, i: any) => a + Number(i.owed), 0) }))
onMounted(async () => {
  const { data, error } = await db.rpc('pay_list')
  loading.value = false
  if (error) { err.value = /pay_list/.test(error.message) ? 'Run supabase/migrations/143_purchase_invoices.sql in the Supabase SQL Editor first.' : error.message; return }
  payees.value = ((data as any).payees || []).map((p: any) => ({ ...p, late: p.invoices.some((i: any) => i.late_days > 0) ? 1 : 0 }))
  awaiting.value = (data as any).awaiting || []
})
</script>

<style scoped>
.pyhead { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap }
.pyhb { display: flex; gap: 10px; flex-wrap: wrap }
.pyt4 { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 12px; margin: 12px 0 }
.pytile { padding: 14px } .pytile b { display: block; font-size: 22px; margin-top: 6px }
.pybad { color: var(--bad, #ff5a4f) } .pywarn { color: var(--warn, #f0b23c) }
.pytabs { display: flex; gap: 6px; flex-wrap: wrap; margin: 6px 0 10px }
.pytabs button { border: 1px solid var(--line, #333); background: transparent; color: inherit; border-radius: 999px; padding: 6px 14px; font: inherit; font-size: 13px; cursor: pointer }
.pytabs button.on { background: var(--accent, #ff6a33); border-color: var(--accent, #ff6a33); color: #fff; font-weight: 600 }
.pyp { margin: 10px 0; padding: 0; overflow: hidden }
.pypt { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; padding: 14px 16px } .pyname { font-size: 16px; font-weight: 700; color: inherit; text-decoration: none } .pyname:hover { color: var(--accent, #ff7a45) }
.pyamt { margin-left: auto; text-align: right; display: flex; flex-direction: column } .pyamt b { font-size: 17px }
.pyr, .pyaw { display: grid; grid-template-columns: minmax(150px, 1.2fr) minmax(0, 2fr) 110px 130px 110px; gap: 6px 14px; align-items: center; padding: 10px 16px; border-top: 1px solid var(--line, #2e2e2e); color: inherit; text-decoration: none }
.pyaw { border: 1px solid var(--line, #2e2e2e); border-radius: 12px; margin: 8px 0 }
.pyr:hover, .pyaw:hover { background: rgba(255, 255, 255, 0.04) }
.pyc1, .pyc4 { display: flex; flex-direction: column; min-width: 0 } .pyc4 { text-align: right } .pyc2 { overflow-wrap: anywhere; min-width: 0 }
@media (max-width: 900px) {
  .pyt4 { grid-template-columns: 1fr 1fr }
  .pyr, .pyaw { grid-template-columns: 1fr auto } .pyc2, .pyc3 { grid-column: 1 / -1 } .pyc2::before, .pyc3::before { content: attr(data-l) ': '; color: var(--muted, #9a9a9a); font-size: 12px } .pyc4 { text-align: right }
}
</style>
