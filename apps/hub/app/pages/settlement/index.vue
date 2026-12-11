<template>
  <div class="om">
    <h1>Settlement</h1>
    <p class="sub">Dealer invoices that are issued and not fully paid. Open one to record the money the dealer sent and keep their transfer slip. Accounts confirm that it reached our account on the <NuxtLink v-if="can('clearing')" to="/reconciliation" class="ac">Bank reconciliation</NuxtLink><template v-else>Bank reconciliation</template> page.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="tiles">
        <div class="card tile"><div class="muted small">Still to receive</div><b>{{ yen(sum.out) }}</b></div>
        <div class="card tile"><div class="muted small">Floating: sent, not cleared</div><b>{{ yen(sum.float) }}</b></div>
        <div class="card tile"><div class="muted small">Overdue</div><b :class="{ bad: sum.late }">{{ sum.late }}</b></div>
      </div>
      <div class="card">
        <p v-if="!orders.length" class="muted">Nothing to settle. Every issued invoice is paid.</p>
        <NuxtLink v-for="o in orders" :key="o.id" :to="'/settlement/' + o.id" class="srow">
          <span class="who"><b>{{ o.party_name }}</b><span class="muted small">{{ o.no }}<template v-if="o.invoice_no"> · invoice {{ o.invoice_no }}</template> · {{ o.car }}</span></span>
          <span class="nums">
            <b :class="{ bad: o.late_days > 0 }">{{ yen(o.outstanding) }}</b>
            <span class="muted small">of {{ yen(o.total) }}<template v-if="o.next_due"> · next due {{ omDay(o.next_due) }}</template></span>
          </span>
          <span class="chips">
            <span v-if="o.late_days > 0" class="chip bad">{{ o.late_days }} days late</span>
            <span v-if="o.floating > 0" class="chip warn">Floating {{ yen(o.floating) }}</span>
          </span>
        </NuxtLink>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const { can } = useAccess()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const orders = ref<any[]>([]), loading = ref(true), err = ref('')
const sum = computed(() => ({ out: orders.value.reduce((a, o) => a + Number(o.outstanding), 0), float: orders.value.reduce((a, o) => a + Number(o.floating), 0), late: orders.value.filter((o) => o.late_days > 0).length }))
onMounted(async () => {
  const { data, error } = await db.rpc('settlement_list')
  loading.value = false
  if (error) { err.value = /settlement_list/.test(error.message) ? 'Run supabase/migrations/125_settlement.sql in the Supabase SQL Editor first.' : error.message; return }
  orders.value = (data as any).orders || []
})
</script>

<style scoped>
.tiles { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; margin-bottom: 12px; }
.tile b { font-size: 22px; display: block; margin-top: 4px; overflow-wrap: anywhere; }
.bad { color: var(--bad); }
.srow { display: grid; grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr) auto; gap: 12px; align-items: center; padding: 12px 4px; border-top: 1px solid var(--line); color: inherit; text-decoration: none; }
.srow:first-child { border-top: 0; }
.srow:hover { background: rgba(255, 255, 255, .03); }
.who, .nums { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.nums { text-align: right; }
.nums b { font-size: 17px; }
.chips { display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }
@media (max-width: 720px) {
  .tiles { grid-template-columns: 1fr; }
  .srow { grid-template-columns: minmax(0, 1fr); gap: 6px; }
  .nums { text-align: left; }
  .chips { justify-content: flex-start; }
}
</style>
