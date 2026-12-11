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
      <div v-else class="card stbl">
        <div class="sth"><span>Dealer and invoice</span><span>Car</span><span class="r">Still to receive</span><span>Next due</span><span>Status</span></div>
        <NuxtLink v-for="o in orders" :key="o.id" :to="'/settlement/' + o.id" class="str">
          <span class="sdealer"><b>{{ o.party_name }}</b><span class="muted small">{{ o.no }}<template v-if="o.invoice_no"> · invoice {{ o.invoice_no }}</template></span></span>
          <span class="scar" data-l="Car">{{ o.car || '—' }}</span>
          <span class="samt r" data-l="Still to receive"><b :class="{ bad: o.late_days > 0 }">{{ yen(o.outstanding) }}</b><span class="muted small">of {{ yen(o.total) }}</span></span>
          <span class="sdue" data-l="Next due">{{ o.next_due ? omDay(o.next_due) : '—' }}</span>
          <span class="schips">
            <span v-if="o.late_days > 0" class="chip bad">{{ o.late_days }} days late</span>
            <span v-if="o.floating > 0" class="chip warn">Floating {{ yen(o.floating) }}</span>
            <span v-if="!(o.late_days > 0) && !(o.floating > 0)" class="muted small">On time</span>
          </span>
        </NuxtLink>
      </div>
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
</style>
