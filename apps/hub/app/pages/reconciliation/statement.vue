<template>
  <div class="om stmtd">
    <BackLink :to="'/reconciliation' + (st ? '?a=' + st.bank_account_id : '')">Bank reconciliation</BackLink>
    <h1>Bank statement</h1>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="st">
      <p class="sub">{{ st.account }} · {{ st.account_no }} · {{ omDay(st.period_from) }} to {{ omDay(st.period_to) }}<br />{{ st.file_name || 'statement' }}, uploaded {{ omDay(st.at) }}<template v-if="st.by"> by {{ st.by }}</template></p>
      <div class="goes">
        <NuxtLink :to="'/reconciliation/match?a=' + st.bank_account_id" class="btn omb">Match side by side</NuxtLink>
        <button v-if="st.file_path" type="button" class="btn ghost omb" @click="view(st.file_path)">View the statement file</button>
      </div>
      <div class="nums">
        <div class="card"><span class="muted small">Opening balance</span><b>{{ yen(st.opening) }}</b></div>
        <div class="card"><span class="muted small">Money in</span><b class="inn">{{ yen(st.in_total) }}</b><span class="muted small">{{ nIn }} line{{ nIn === 1 ? '' : 's' }}</span></div>
        <div class="card"><span class="muted small">Money out</span><b class="outt">{{ yen(st.out_total) }}</b><span class="muted small">{{ nOut }} line{{ nOut === 1 ? '' : 's' }}</span></div>
        <div class="card"><span class="muted small">Closing balance</span><b>{{ yen(st.closing) }}</b></div>
      </div>
      <p class="muted small">{{ st.new_count }} of {{ st.line_count }} lines were new when this was uploaded<template v-if="st.line_count > st.new_count">; the rest were already on file from an earlier statement</template>. Money in: {{ matched }} matched or set aside, {{ openIn }} still open.</p>

      <div class="card lines">
        <div class="lhead"><b>Lines</b><div class="chips"><button v-for="c in CH" :key="c.k" type="button" :class="{ on: show === c.k }" @click="show = c.k">{{ c.t }}</button></div></div>
        <div class="th"><span>Date</span><span>Description</span><span class="r">Out</span><span class="r">In</span><span class="r">Balance</span><span>Status</span></div>
        <div class="body">
          <div v-for="l in shown" :key="l.id" class="tr" :class="{ fee: /手数料/.test(l.description) }">
            <span class="sdate">{{ omDay(l.tx_date) }}</span>
            <span class="sdesc">{{ l.description }}</span>
            <span class="am r out" :class="{ z: !l.out_amt }"><i class="lbl">Out</i>{{ l.out_amt ? yen(l.out_amt) : '—' }}</span>
            <span class="am r in" :class="{ z: !l.in_amt }"><i class="lbl">In</i>{{ l.in_amt ? yen(l.in_amt) : '—' }}</span>
            <span class="am r bal"><i class="lbl">Balance</i>{{ yen(l.balance) }}</span>
            <span class="stt">
              <template v-if="l.in_amt > 0">
                <span v-if="l.status === 'matched'" class="chip ok">Matched</span>
                <span v-else-if="l.status === 'ignored'" class="chip">Set aside</span>
                <span v-else class="chip warn">Open</span>
              </template>
              <span v-else-if="l.charge_for" class="muted small">Charge of a transfer</span>
              <span v-for="m in l.matches" :key="m.no + m.kind" class="muted small">→ {{ m.party }} · {{ m.no }} {{ omWhat[m.kind] }}<template v-if="m.receipt_no"> · {{ m.receipt_no }}</template></span>
              <span v-if="l.status === 'ignored' && l.note" class="muted small">{{ l.note }}</span>
            </span>
          </div>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omWhat, omOpenFile } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb(), route = useRoute()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), err = ref(''), st = ref<any>(null), lines = ref<any[]>([]), show = ref<'all' | 'in' | 'out' | 'open'>('all')
const CH = [{ k: 'all', t: 'All' }, { k: 'in', t: 'Money in' }, { k: 'out', t: 'Money out' }, { k: 'open', t: 'Open' }] as const
const nIn = computed(() => lines.value.filter((l) => l.in_amt > 0).length), nOut = computed(() => lines.value.filter((l) => l.out_amt > 0).length)
const openIn = computed(() => lines.value.filter((l) => l.in_amt > 0 && l.status === 'open').length)
const matched = computed(() => lines.value.filter((l) => l.in_amt > 0 && l.status !== 'open').length)
const shown = computed(() => lines.value.filter((l) => show.value === 'all' || (show.value === 'in' ? l.in_amt > 0 : show.value === 'out' ? l.out_amt > 0 : l.in_amt > 0 && l.status === 'open')))
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
onMounted(async () => {
  const { data, error } = await db.rpc('bank_statement_detail', { p_statement: String(route.query.id || '') })
  loading.value = false
  if (error) { err.value = /bank_statement_detail|schema cache/.test(error.message) ? 'Run supabase/migrations/131_bank_statement_detail.sql in the Supabase SQL Editor.' : error.message; return }
  st.value = (data as any).statement; lines.value = (data as any).lines || []
})
</script>

<style scoped>
.goes { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 12px; }
.nums { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; margin-bottom: 12px; }
.nums .card { display: flex; flex-direction: column; gap: 2px; min-width: 0; } .nums b { font-size: 1.15rem; font-variant-numeric: tabular-nums; overflow-wrap: anywhere; }
.inn { color: var(--ok); } .outt { color: var(--bad); }
.lines { padding: 0; overflow: hidden; margin: 12px 0 20px; }
.lhead { display: flex; gap: 10px; align-items: center; justify-content: space-between; flex-wrap: wrap; padding: 12px 14px; border-bottom: 1px solid var(--line); }
.chips { display: flex; gap: 6px; flex-wrap: wrap; } .chips button { background: none; border: 1px solid var(--line); color: var(--mu); border-radius: 999px; padding: 6px 12px; font: inherit; cursor: pointer; min-height: 36px; } .chips button.on { border-color: var(--ac); color: var(--tx); }
.th, .tr { display: grid; grid-template-columns: 108px minmax(0, 1fr) 110px 110px 120px 190px; gap: 10px; align-items: start; padding: 8px 14px; }
.th { font-size: 12px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; border-bottom: 1px solid var(--line); }
.tr { border-top: 1px solid var(--line); } .body .tr:first-child { border-top: 0; }
.tr.fee .sdesc { color: var(--mu); }
.r { text-align: right; font-variant-numeric: tabular-nums; } .am.z { color: var(--mu); } .am.in:not(.z) { color: var(--ok); } .am.out:not(.z) { color: var(--bad); }
.sdesc { overflow-wrap: anywhere; } .lbl { display: none; }
.stt { display: flex; flex-direction: column; gap: 2px; align-items: flex-start; min-width: 0; overflow-wrap: anywhere; }
@media (max-width: 1100px) {
  .th, .tr { grid-template-columns: 100px minmax(0, 1fr) 100px 100px 110px; }
  .th span:last-child { display: none; } .stt { grid-column: 2 / -1; }
}
@media (max-width: 760px) {
  .nums { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .th { display: none; }
  .tr { grid-template-columns: minmax(0, 1fr) auto; gap: 4px 12px; padding: 12px 14px; }
  .tr .sdate { grid-column: 1; font-size: 12px; color: var(--mu); }
  .tr .sdesc { grid-column: 1 / -1; grid-row: 2; font-weight: 600; }
  .tr .am.z { display: none; }
  .tr .am.out, .tr .am.in { grid-column: 2; grid-row: 1; font-weight: 700; text-align: right; }
  .tr .am.bal { grid-column: 1 / -1; grid-row: 3; text-align: left; font-size: 12px; color: var(--mu); }
  .tr .stt { grid-column: 1 / -1; grid-row: 4; }
  .tr .lbl { display: inline; font-style: normal; font-size: 11px; font-weight: 400; color: var(--mu); margin-right: 6px; }
}
@media (max-width: 400px) { .nums b { font-size: 1rem; } }
</style>
