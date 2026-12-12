<template>
  <div class="om">
    <div class="shead"><h1>Settlement</h1><NuxtLink to="/settlement/new" class="btn omb">+ New settlement</NuxtLink></div>
    <p class="sub">Dealer invoices that are issued and not fully paid. When a dealer sends money, press New settlement: record the transfer and slip, then choose which invoices it pays. Accounts confirm that it reached our account on the <NuxtLink v-if="can('clearing')" to="/reconciliation" class="ac">Bank reconciliation</NuxtLink><template v-else>Bank reconciliation</template> page.</p>
    <div v-if="route.query.saved" class="okmsg" role="status" style="margin-bottom: 10px">Settlement saved. The money is floating until Accounts reconcile it from the bank statement.</div>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="tiles" :class="{ t4: sum.unas > 0 }">
        <div class="card tile"><div class="muted small">Still to receive</div><b>{{ yen(sum.out) }}</b></div>
        <div class="card tile"><div class="muted small">Floating: sent, not cleared</div><b>{{ yen(sum.float) }}</b></div>
        <div class="card tile"><div class="muted small">Not yet sent by dealers</div><b>{{ yen(sum.out - sum.float) }}</b></div>
        <div v-if="sum.unas > 0" class="card tile"><div class="muted small">Not yet assigned</div><b class="warnc">{{ yen(sum.unas) }}</b></div>
        <div class="card tile"><div class="muted small">Overdue</div><b :class="{ bad: sum.late }">{{ sum.late }}</b></div>
      </div>
      <div v-if="unassigned.length" class="card unas" aria-label="Money not yet assigned">
        <h2>Money not yet assigned</h2>
        <p class="muted small">The dealer sent this money but it is not yet assigned to an invoice. It cannot be reconciled with the bank statement until it is.</p>
        <NuxtLink v-for="t in unassigned" :key="t.id" :to="'/settlement/new?t=' + t.id" class="urow">
          <span class="udealer"><b>{{ t.party }}</b><span class="muted small">Sent {{ omDay(t.transfer_on) }}<template v-if="t.bank"> · to {{ t.bank }}</template><template v-if="t.bank_ref"> · ref {{ t.bank_ref }}</template></span></span>
          <span class="samt r"><b class="warnc">{{ yen(t.remaining) }}</b><span class="muted small">of {{ yen(t.amount) }}</span></span>
          <span class="ac small">Assign →</span>
        </NuxtLink>
      </div>
      <p v-if="!orders.length" class="card muted">Nothing to settle. Every issued invoice is paid.</p>
      <template v-else>
        <div class="sgtabs" role="tablist" aria-label="Show">
          <button v-for="t in VIEWS" :key="t.key" type="button" role="tab" :class="{ on: view === t.key }" :aria-selected="view === t.key" @click="view = t.key">{{ t.label }} · {{ t.n }}</button>
          <span class="sgall"><button type="button" @click="setAll(true)">Expand all</button><button type="button" @click="setAll(false)">Collapse all</button></span>
        </div>
        <p v-if="!groups.length" class="card muted">Nothing in this view.</p>
        <div v-for="g in groups" :key="g.key" class="card sgd">
          <button type="button" class="sgh" :aria-expanded="open[g.key] !== false" @click="open[g.key] = open[g.key] === false">
            <span class="sgtog" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.200" stroke-linecap="round" aria-hidden="true"><path v-if="open[g.key] === false" d="M12 6v12M6 12h12" /><path v-else d="M6 12h12" /></svg></span>
            <span class="sgn"><b>{{ g.name }}</b><span class="muted small">{{ g.orders.length }} invoice{{ g.orders.length === 1 ? '' : 's' }}<template v-if="g.late"> · oldest {{ g.late }} days late</template><template v-else-if="g.next"> · next due {{ omDay(g.next) }}</template></span></span>
            <span class="sgm"><span class="muted small">Invoiced</span><b>{{ yen(g.total) }}</b></span>
            <span class="sgm"><span class="muted small">Cleared</span><b class="sgok">{{ yen(g.cleared) }}</b></span>
            <span class="sgm"><span class="muted small">Floating</span><b :class="{ sgwarn: g.float > 0 }">{{ yen(g.float) }}</b></span>
            <span class="sgm"><span class="muted small">Still owes</span><b :class="{ sgbad: g.late > 0 }">{{ yen(g.owes) }}</b></span>
          </button>
          <div class="sgbar" aria-hidden="true"><span class="sgb1" :style="{ width: pct(g.cleared, g.total) + '%' }" /><span class="sgb2" :style="{ width: pct(g.float, g.total) + '%' }" /></div>
          <template v-if="open[g.key] !== false">
            <NuxtLink v-for="o in g.orders" :key="o.id" :to="'/settlement/' + o.id" class="str sgrow">
              <span class="sdealer"><b>{{ o.no }}<template v-if="o.invoice_no"> · invoice {{ o.invoice_no }}</template></b><span class="muted small">{{ o.car || '—' }}</span>
                <span class="small sgdue"><span class="muted">{{ dueOf(o).label }}</span> {{ dueOf(o).date ? omDay(dueOf(o).date) : '—' }}<span v-if="o.late_days > 0" class="chip bad">{{ o.late_days }} days late</span><span v-else-if="dueOf(o).date" class="muted"> · on time</span></span></span>
              <span class="sgm" data-l="Invoiced"><b>{{ yen(o.total) }}</b></span>
              <span class="sgm" data-l="Cleared"><b :class="{ sgok: o.total - o.outstanding > 0 }">{{ yen(o.total - o.outstanding) }}</b></span>
              <span class="sgm" data-l="Floating"><b :class="{ sgwarn: o.floating > 0 }">{{ yen(o.floating) }}</b></span>
              <span class="sgm" data-l="Still owes"><b :class="{ sgbad: o.late_days > 0 }">{{ yen(o.outstanding) }}</b></span>
            </NuxtLink>
          </template>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const route = useRoute()
const { can } = useAccess()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const unassigned = ref<any[]>([]), orders = ref<any[]>([]), loading = ref(true), err = ref('')
const sum = computed(() => ({ out: orders.value.reduce((a, o) => a + Number(o.outstanding), 0), float: orders.value.reduce((a, o) => a + Number(o.floating), 0), late: orders.value.filter((o) => o.late_days > 0).length, unas: unassigned.value.reduce((a, t) => a + Number(t.remaining), 0) }))
// the next payment still waiting: the deposit while any of it is unpaid, then the balance
const dueOf = (o: any) => (Number(o.deposit_left) > 0 && o.deposit_due ? { label: 'Deposit due', date: o.deposit_due } : o.balance_due ? { label: 'Balance due', date: o.balance_due } : { label: 'Due', date: o.deposit_due || '' })
const VIEWS = computed(() => [{ key: 'all', label: 'All dealers', n: build('all').length }, { key: 'late', label: 'Overdue', n: build('late').length }, { key: 'float', label: 'Floating', n: build('float').length }])
const view = ref('all'), open = ref<Record<string, boolean>>({})
const pct = (a: number, t: number) => (t > 0 ? Math.min(100, Math.round((a / t) * 100)) : 0)
function build(v: string) {
  const m = new Map<string, any>()
  for (const o of orders.value) {
    if (v === 'late' && !(o.late_days > 0)) continue
    if (v === 'float' && !(o.floating > 0)) continue
    const k = o.ap_id || o.party_name
    if (!m.has(k)) m.set(k, { key: k, name: o.party_name, orders: [], total: 0, cleared: 0, float: 0, owes: 0, late: 0, next: '' })
    const g = m.get(k)
    g.orders.push(o); g.total += Number(o.total); g.cleared += Number(o.total) - Number(o.outstanding); g.float += Number(o.floating); g.owes += Number(o.outstanding); g.late = Math.max(g.late, Number(o.late_days) || 0)
    const dd = dueOf(o).date; if (dd && (!g.next || dd < g.next)) g.next = dd
  }
  return [...m.values()].sort((a, b) => b.late - a.late || b.owes - a.owes)
}
const groups = computed(() => build(view.value))
function setAll(v: boolean) { open.value = Object.fromEntries(groups.value.map((g) => [g.key, v])) }
onMounted(async () => {
  const { data, error } = await db.rpc('settlement_list')
  loading.value = false
  if (error) { err.value = /settlement_list/.test(error.message) ? 'Run supabase/migrations/125_settlement.sql in the Supabase SQL Editor first.' : error.message; return }
  orders.value = (data as any).orders || []
  const u = await db.rpc('settlement_unassigned')
  unassigned.value = u.error ? [] : (u.data as any[]) || []
})
</script>

<style scoped>
.shead { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
.warnc { color: var(--warn); }
.unas { margin-bottom: 12px; }
.urow { display: grid; grid-template-columns: minmax(0, 1fr) auto 90px; gap: 14px; align-items: center; padding: 12px 0; border-top: 1px solid var(--line); color: inherit; text-decoration: none; }
.urow:hover { background: rgba(255, 255, 255, .03); }
.udealer { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
@media (max-width: 600px) { .urow { grid-template-columns: minmax(0, 1fr) auto; } .urow .ac { grid-column: 1 / -1; } }
.tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 12px; margin-bottom: 12px; }
.tile b { font-size: 22px; display: block; margin-top: 4px; overflow-wrap: anywhere; }
.bad { color: var(--bad); }
.stbl { padding: 0; overflow: hidden; }
.sth, .str { display: grid; grid-template-columns: minmax(170px, 1.2fr) minmax(200px, 1.5fr) 140px 110px minmax(150px, 190px); gap: 14px; align-items: center; padding: 12px 18px; }
.sth { font-size: 12px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; border-bottom: 1px solid var(--line); background: rgba(255, 255, 255, .02); }
.str { border-top: 1px solid var(--line); color: inherit; text-decoration: none; }
.sth + .str { border-top: 0; }
.str:hover { background: rgba(255, 255, 255, .035); }
.sdealer, .samt { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.samt b { font-size: 16px; }
.r { text-align: right; }
.schips { display: flex; gap: 6px; flex-wrap: wrap; }
@media (max-width: 1000px) {
  .sth { display: none; }
  .str { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px 14px; padding: 16px; align-items: start; }
  .sdealer { grid-column: 1 / -1; }
  .scar { grid-column: 1 / -1; font-size: 13px; color: var(--mu); }
  .scar::before { display: none; }
  .str > [data-l]:not(.scar)::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; margin-bottom: 3px; }
  .samt { align-items: flex-start; } .r { text-align: left; }
  .schips { grid-column: 1 / -1; }
}
@media (max-width: 1000px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; } .tiles:not(.t4) .tile:first-child { grid-column: 1 / -1; } }

.sgtabs { display: flex; gap: 6px; flex-wrap: wrap; margin: 4px 0 12px }
.sgtabs button { border: 1px solid var(--line, #333); background: transparent; color: inherit; border-radius: 999px; padding: 6px 14px; font: inherit; font-size: 13px; cursor: pointer }
.sgtabs button.on { background: var(--accent, #ff6a33); border-color: var(--accent, #ff6a33); color: #fff; font-weight: 600 }
.sgd { margin: 10px 0; padding: 0; overflow: hidden }
.sgh { display: grid; grid-template-columns: 30px minmax(160px, 1.6fr) repeat(4, minmax(110px, 1fr)); gap: 8px 16px; align-items: center; width: 100%; padding: 14px 16px; background: none; border: 0; color: inherit; font: inherit; text-align: left; cursor: pointer }
.sgn { display: flex; flex-direction: column; min-width: 0 } .sgn b { font-size: 16px }
.sgm { display: flex; flex-direction: column; text-align: right } .sgm b { font-size: 15px }
.sgok { color: var(--ok, #4fc27a) } .sgwarn { color: var(--warn, #f0b23c) } .sgbad { color: var(--bad, #ff5a4f) }
.sgbar { height: 6px; background: rgba(255, 255, 255, 0.08); margin: 0 16px 12px; border-radius: 4px; overflow: hidden; display: flex }
.sgb1 { background: var(--ok, #4fc27a) } .sgb2 { background: var(--warn, #f0b23c) }
@media (max-width: 800px) { .sgh { grid-template-columns: 30px 1fr 1fr } .sgn { grid-column: 2 / -1 } .sgh .sgm { text-align: left } .sgh > :nth-child(3), .sgh > :nth-child(5) { grid-column: 2 } .sgh > :nth-child(4), .sgh > :nth-child(6) { grid-column: 3 } }
.sgd .sgrow { grid-template-columns: 30px minmax(160px, 1.6fr) repeat(4, minmax(110px, 1fr)); gap: 8px 16px; padding: 12px 16px; align-items: start }
.sgtog { width: 28px; height: 28px; border: 1px solid var(--line, #444); border-radius: 8px; display: inline-flex; align-items: center; justify-content: center; color: var(--accent, #ff7a45) } .sgtog svg { width: 16px; height: 16px }
.sgh:hover .sgtog { background: rgba(255, 255, 255, .06) }
.sgrow::before { content: ''; }
.sgall { margin-left: auto; display: flex; gap: 6px } .sgall button { background: none; border: 0; color: var(--accent, #ff7a45); cursor: pointer; font: inherit; font-size: 13px }
.sgdue { display: flex; align-items: center; gap: 6px; flex-wrap: wrap }
.sgrow .sgm b { font-size: 15px; font-weight: 600 } .sgrow .sgm { padding-top: 2px }
@media (max-width: 800px) { .sgd .sgrow { grid-template-columns: repeat(2, minmax(0, 1fr)) } .sgrow::before { display: none } .sgd .sgrow .sdealer { grid-column: 1 / -1 } .sgrow .sgm::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu, #9a9a9a); text-transform: uppercase; letter-spacing: .03em } }
</style>
