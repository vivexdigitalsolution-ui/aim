<template>
  <div class="om pyd">
    <BackLink to="/payables">Payables</BackLink>
    <div v-if="err" class="err" role="alert" style="margin: 10px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <div class="pydh"><h1>{{ d.name }} <span class="chip">{{ KIND[d.kind] || d.kind }}</span></h1>
        <div class="pydb"><NuxtLink :to="'/payables/pay'" class="btn ghost">Record payment</NuxtLink><NuxtLink to="/payables/new" class="btn omb">+ Key in purchase invoice</NuxtLink></div></div>
      <p class="muted small">{{ [d.invoiced_by ? 'Invoiced by ' + d.invoiced_by : '', d.member_no ? 'Member ' + d.member_no : '', termText(d)].filter(Boolean).join(' · ') }}<template v-if="d.note"> · {{ d.note }}</template></p>
      <div class="pyt3">
        <div class="card pytile"><div class="muted small">Still to pay</div><b :class="{ pybad: late }">{{ yen(sum.owed) }}</b></div>
        <div class="card pytile"><div class="muted small">Sent, not cleared</div><b>{{ yen(sum.float) }}</b></div>
        <div class="card pytile"><div class="muted small">Invoiced in total</div><b>{{ yen(sum.total) }}</b></div>
      </div>
      <div class="card pyg"><h2>Pay to</h2>
        <p v-if="!d.banks.length" class="muted small">No bank account saved. Add one on the <NuxtLink to="/payables/payees" class="ac">Payees</NuxtLink> page.</p>
        <p v-for="(b, i) in d.banks" :key="i" class="small"><b>{{ b.purpose }}</b> · {{ [b.bank_name, b.branch, b.account_no].filter(Boolean).join(' · ') }} <span class="muted">{{ b.account_name }}</span></p></div>
      <div class="card pyg"><h2>Invoices</h2>
        <p v-if="!d.invoices.length" class="muted small">No invoice yet.</p>
        <NuxtLink v-for="i in d.invoices" :key="i.id" :to="'/payables/' + i.id" class="pyi">
          <span><b>{{ i.invoice_no || i.no }}</b><span class="muted small">{{ [i.venue, omDay(i.invoice_date), i.cars].filter(Boolean).join(' · ') }}</span></span>
          <span class="muted small">{{ i.due_date ? 'Due ' + omDay(i.due_date) : 'No due date' }}</span>
          <span class="r"><b>{{ yen(i.owed) }}</b><span class="muted small">of {{ yen(i.total) }}</span></span>
          <span><span v-if="i.late_days > 0" class="chip bad">{{ i.late_days }} days late</span><span v-else-if="i.owed <= 0" class="chip ok">Paid</span><span v-else-if="i.floating > 0" class="chip warn">Floating</span></span>
        </NuxtLink></div>
      <div class="card pyg"><h2>Payments</h2>
        <p v-if="!d.payments.length" class="muted small">No payment yet.</p>
        <div v-for="p in d.payments" :key="p.id" class="pypay"><span><b>{{ yen(p.amount) }}</b><span class="muted small"> · sent {{ omDay(p.paid_on) }}{{ p.reference ? ' · ref ' + p.reference : '' }} · pays {{ p.invoices }}</span></span>
          <span class="chip" :class="p.status === 'cleared' ? 'ok' : 'warn'">{{ p.status === 'cleared' ? 'Cleared ' + omDay(p.cleared_on) : 'Floating' }}</span>
          <button v-if="p.slip_path" type="button" class="ac small pylk" @click="openFile(p.slip_path)">Slip</button></div></div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../../packages/base/app/utils/orderMoney'
import { payFileOpen } from '../../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const KIND: Record<string, string> = { auction: 'Auction house', platform: 'Auction platform', freight: 'Freight', insurance: 'Insurance', transport: 'Inland transport', other: 'Other' }
const termText = (x: any) => !x.term_kind ? 'Term not set' : x.term_kind === 'days_after_sale' ? x.term_days + ' days after the sale' : x.term_kind === 'days_after_invoice' ? x.term_days + ' days after the invoice' : x.term_kind === 'end_of_month' ? 'End of the month' : x.term_kind === 'prepaid' ? 'Prepaid' : 'Date on the invoice'
const d = ref<any>(null), loading = ref(true), err = ref('')
const sum = computed(() => ({ owed: (d.value?.invoices || []).reduce((a: number, i: any) => a + Number(i.owed), 0), float: (d.value?.invoices || []).reduce((a: number, i: any) => a + Number(i.floating), 0), total: (d.value?.invoices || []).reduce((a: number, i: any) => a + Number(i.total), 0) }))
const late = computed(() => (d.value?.invoices || []).some((i: any) => i.late_days > 0))
onMounted(async () => {
  const { data, error } = await db.rpc('pay_payee_page', { p_id: String(route.params.id) })
  loading.value = false
  if (error || !data) { err.value = /pay_payee_page/.test(error?.message || '') ? 'Run supabase/migrations/145_payables_views.sql in the Supabase SQL Editor first.' : error?.message || 'Payee not found'; return }
  d.value = data
})
async function openFile(path: string) { try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
</script>

<style scoped>
.pydh { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap } .pydb { display: flex; gap: 10px; flex-wrap: wrap }
.pyt3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; margin: 12px 0 }
.pytile { padding: 14px } .pytile b { display: block; font-size: 22px; margin-top: 6px } .pybad { color: var(--bad, #ff5a4f) }
.pyg { margin: 12px 0; padding: 16px }
.pyi { display: grid; grid-template-columns: minmax(0, 2fr) 130px 150px 130px; gap: 8px 14px; align-items: center; padding: 10px 0; border-top: 1px solid var(--line, #2e2e2e); color: inherit; text-decoration: none }
.pyi > span { display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere } .pyi .r { text-align: right }
.pypay { display: flex; gap: 12px; align-items: center; flex-wrap: wrap; padding: 8px 0; border-top: 1px solid var(--line, #2e2e2e) }
.pylk { background: none; border: 0; cursor: pointer; font: inherit }
@media (max-width: 800px) { .pyt3 { grid-template-columns: 1fr } .pyi { grid-template-columns: 1fr auto } }
</style>
