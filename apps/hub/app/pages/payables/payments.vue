<template>
  <div class="om">
    <div class="shead"><h1>Payments</h1><NuxtLink to="/payables/pay" class="btn omb">+ Record a payment</NuxtLink></div>
    <p class="sub">Money we sent to suppliers. When you pay, press Record a payment: record the transfer and slip, then choose which invoices it pays. Accounts confirm it left our account on the <NuxtLink v-if="can('clearing')" to="/reconciliation" class="ac">Bank reconciliation</NuxtLink><template v-else>Bank reconciliation</template> page.</p>
    <div v-if="route.query.paid" class="okmsg" role="status" style="margin-bottom: 10px">Payment recorded. It is floating until Accounts match it to the bank statement.</div>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="tiles">
        <div class="card tile"><div class="muted small">Still to pay</div><b>{{ yen(sum.owed) }}</b></div>
        <div class="card tile"><div class="muted small">Floating: sent, not cleared</div><b :class="{ warnc: sum.float > 0 }">{{ yen(sum.float) }}</b></div>
        <div class="card tile"><div class="muted small">Cleared this month</div><b class="good">{{ yen(sum.month) }}</b></div>
        <div class="card tile"><div class="muted small">Invoices overdue</div><b :class="{ bad: sum.late }">{{ sum.late }}</b></div>
      </div>
      <p v-if="!pays.length" class="card muted">No payment recorded yet.</p>
      <template v-else>
        <div class="pytabs" role="tablist" aria-label="Show">
          <button v-for="t in VIEWS" :key="t.key" type="button" role="tab" :class="{ on: view === t.key }" :aria-selected="view === t.key" @click="view = t.key">{{ t.label }} · {{ t.n }}</button>
        </div>
        <p v-if="!groups.length" class="card muted">Nothing in this view.</p>
        <div v-for="g in groups" :key="g.name" class="card pygrp">
          <div class="pygh"><span class="nwwhat"><b>{{ g.name }}</b><span class="muted small">{{ g.rows.length }} payment{{ g.rows.length === 1 ? '' : 's' }} · still to pay {{ yen(g.owed) }}</span></span><b class="pyamt">{{ yen(g.total) }}</b></div>
          <div v-for="x in g.rows" :key="x.id" class="pygr">
            <span class="nwwhat">
              <NuxtLink v-if="x.to" :to="x.to" class="pylink"><b>{{ omDay(x.paid_on) }} · invoice {{ x.invoices }}</b></NuxtLink><b v-else>{{ omDay(x.paid_on) }} · invoice {{ x.invoices }}</b>
              <span class="muted small">{{ x.about }}</span></span>
            <span class="muted small">{{ x.bank }}<template v-if="x.reference"> · ref {{ x.reference }}</template></span>
            <span class="muted small">{{ x.fee ? 'bank charge ' + yen(x.fee) : '' }}</span>
            <span><span class="chip" :class="x.status === 'cleared' ? 'ok' : 'warn'">{{ x.status === 'cleared' ? 'Cleared ' + omDay(x.cleared_on) : 'Floating' }}</span></span>
            <b class="pyamt">{{ yen(x.amount) }}</b>
            <span class="pyslip"><button v-if="x.slip_path" type="button" class="ac small" @click="openSlip(x.slip_path)">Slip</button></span>
          </div>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omToday } from '../../../../../packages/base/app/utils/orderMoney'
import { payFileOpen } from '../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute()
const { can } = useAccess()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), err = ref(''), view = ref('all')
const pays = ref<any[]>([]), payees = ref<any[]>([])
const sum = computed(() => ({
  owed: payees.value.reduce((a, p) => a + Number(p.owed), 0),
  float: pays.value.filter((x) => x.status === 'recorded').reduce((a, x) => a + Number(x.amount), 0),
  month: pays.value.filter((x) => x.status === 'cleared' && String(x.cleared_on).slice(0, 7) === omToday().slice(0, 7)).reduce((a, x) => a + Number(x.amount), 0),
  late: payees.value.flatMap((p) => p.invoices).filter((i: any) => i.late_days > 0).length,
}))
const inView = (x: any, v: string) => v === 'all' || (v === 'float' ? x.status === 'recorded' : x.status === 'cleared')
const VIEWS = computed(() => [['all', 'All'], ['float', 'Floating'], ['clear', 'Cleared']].map(([key, label]) => ({ key: key!, label, n: pays.value.filter((x) => inView(x, key!)).length })))
// by supplier; the invoice's venue and cars are shown when its number points to exactly one invoice
const groups = computed(() => {
  const m = new Map<string, any>()
  for (const x of pays.value.filter((p) => inView(p, view.value))) {
    const p = payees.value.find((y) => y.name === x.payee)
    if (!m.has(x.payee)) m.set(x.payee, { name: x.payee, owed: Number(p?.owed || 0), total: 0, rows: [] })
    const g = m.get(x.payee)
    const found = String(x.invoices || '').split(', ').map((no) => (p?.invoices || []).filter((i: any) => (i.invoice_no || i.no) === no))
    const one = found.filter((f) => f.length === 1).map((f) => f[0])
    g.total += Number(x.amount)
    g.rows.push({ ...x, to: found.length === 1 && one.length === 1 ? '/payables/' + one[0].id : '', about: one.map((i: any) => [i.venue, i.cars].filter(Boolean).join(' · ')).filter(Boolean).join(' | ') })
  }
  return [...m.values()].sort((a, b) => a.name.localeCompare(b.name))
})
async function openSlip(path: string) { try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
onMounted(async () => {
  const [a, b] = await Promise.all([db.rpc('pay_payments_list'), db.rpc('pay_list')])
  loading.value = false
  const e = a.error || b.error
  if (e) { err.value = /pay_(payments_list|list)/.test(e.message) ? 'Run supabase/migrations/143_purchase_invoices.sql and 144_payments_out.sql in the Supabase SQL Editor first.' : e.message; return }
  pays.value = (a.data as any[]) || []
  payees.value = (b.data as any).payees || []
})
</script>

<style scoped>
.shead { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap }
.tiles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; margin-bottom: 12px }
.tiles .card { margin: 0 }
.tile b { font-size: 22px; display: block; margin-top: 4px; overflow-wrap: anywhere }
.bad { color: var(--bad) } .good { color: var(--ok) } .warnc { color: var(--warn) }
.pytabs { display: flex; gap: 6px; flex-wrap: wrap; margin: 4px 0 12px }
.pytabs button { border: 1px solid var(--line, #333); background: transparent; color: inherit; border-radius: 999px; padding: 6px 14px; font: inherit; font-size: 13px; cursor: pointer }
.pytabs button.on { background: var(--ac); border-color: var(--ac); color: #fff; font-weight: 600 }
.pygrp { margin: 10px 0; padding: 0; overflow: hidden }
.pygh { display: flex; justify-content: space-between; align-items: center; gap: 12px; padding: 14px 16px; font-size: 16px }
.pygr { display: grid; grid-template-columns: minmax(200px, 1.6fr) minmax(120px, 1fr) 90px 130px 120px 40px; gap: 6px 12px; align-items: center; padding: 12px 16px; border-top: 1px solid var(--line) }
.nwwhat { display: flex; flex-direction: column; gap: 2px; min-width: 0; overflow-wrap: anywhere }
.pyamt { text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums }
.pylink { color: inherit } .pylink:hover { color: var(--ac) }
.pyslip { text-align: right } .pyslip button { background: none; border: 0; cursor: pointer; font: inherit; padding: 4px 0 }
@media (max-width: 1200px) { .pygr { grid-template-columns: minmax(0, 1fr) auto; } .pygr > :first-child { grid-column: 1 / -1 } .pygr > .pyamt { grid-row: 3; grid-column: 2 } .pyslip { grid-column: 2 } }
@media (max-width: 800px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px } }
</style>
