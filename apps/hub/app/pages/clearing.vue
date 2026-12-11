<template>
  <div class="om">
    <h1>Clearing</h1>
    <p class="sub">The dealer has sent the money and staff have kept the slip. Confirm here when it has reached our Japan account: the date on the bank statement, the amount that arrived and the bank reference. Only then does it count as received.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="card sum"><span>Floating: waiting to clear</span><b>{{ yen(total) }}</b><span class="muted small">{{ queue.length }} transfer{{ queue.length === 1 ? '' : 's' }}</span></div>
      <p v-if="!queue.length" class="card muted">Nothing is waiting to be confirmed.</p>
      <form v-for="p in queue" :key="p.id" class="card item" @submit.prevent="clear(p)">
        <div class="head">
          <span class="who"><b>{{ p.party }}</b><span class="muted small">{{ p.no }}<template v-if="p.invoice_no"> · invoice {{ p.invoice_no }}</template> · {{ p.car }}</span></span>
          <span class="amt"><b>{{ yen(p.amount) }}</b><span class="muted small">{{ omWhat[p.kind] }}</span></span>
        </div>
        <div class="muted small meta">
          <span>Dealer transferred {{ omDay(p.transfer_on) }}</span><span v-if="p.bank_ref">Dealer’s ref {{ p.bank_ref }}</span><span v-if="p.sent_amount">{{ p.sent_currency || '' }} {{ Number(p.sent_amount).toLocaleString('en-US') }} sent</span><span v-else-if="p.sent_currency">Paid in {{ p.sent_currency }}</span><span v-else-if="p.sent_myr">RM{{ p.sent_myr }} sent</span><span v-if="p.by">Recorded by {{ p.by }}</span>
          <button v-if="p.slip_path" type="button" class="linkbtn" @click="view(p.slip_path)">View slip</button>
        </div>
        <div v-if="(p.parts || []).length > 1" class="parts small">One transfer paying {{ p.parts.length }} invoices:
          <span v-for="w in p.parts" :key="w.order_id + w.kind"><b>{{ w.no }}</b> {{ omWhat[w.kind] }} {{ yen(w.amount) }}</span>
          <span class="muted">If less arrived, every invoice gets its share and the rest stays outstanding.</span></div>
        <div class="omgrid">
          <label class="f">Date on the bank statement<input v-model="fm[p.id].on" type="date" :min="String(p.transfer_on).slice(0, 10)" :max="today" required /></label>
          <label class="f">Amount that arrived (¥)<OmNum v-model="fm[p.id].amount" pre="¥" required /></label>
          <label class="f omwide">Bank reference from the statement<input v-model="fm[p.id].ref" required /></label>
        </div>
        <p v-if="Number(fm[p.id].amount) > 0 && Number(fm[p.id].amount) < Number(p.amount)" class="warn small">¥{{ (Number(p.amount) - Number(fm[p.id].amount)).toLocaleString('en-US') }} less than the dealer sent (bank charges?). The difference stays outstanding on the invoice.</p>
        <div class="omrow omactions"><button class="btn omb" :disabled="busy === p.id">Confirm: it cleared</button><NuxtLink :to="'/settlement/' + p.order_id" class="btn ghost omb">Open settlement</NuxtLink></div>
      </form>

      <h2 class="grp">Cleared in the last 30 days</h2>
      <div class="card">
        <p v-if="!done.length" class="muted small">None yet.</p>
        <div v-for="p in done" :key="p.id" class="drow">
          <span class="who"><b>{{ p.party }}</b><span class="muted small">{{ p.no }} · {{ omWhat[p.kind] }} · sent {{ omDay(p.transfer_on) }} · cleared {{ omDay(p.cleared_on) }}<template v-if="p.receipt_no"> · {{ p.receipt_no }}</template></span></span>
          <b>{{ yen(p.amount) }}</b>
          <button v-if="p.slip_path" type="button" class="linkbtn" @click="view(p.slip_path)">Slip</button>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omWhat, omOpenFile } from '../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const queue = ref<any[]>([]), done = ref<any[]>([]), today = ref(''), loading = ref(true), err = ref(''), msg = ref(''), busy = ref('')
const fm = reactive<Record<string, { on: string; amount: number | ''; ref: string }>>({})
const total = computed(() => queue.value.reduce((a, p) => a + Number(p.amount), 0))
async function load() {
  const { data, error } = await db.rpc('clearing_list')
  loading.value = false
  if (error) { err.value = /clearing_list/.test(error.message) ? 'Run supabase/migrations/125_settlement.sql in the Supabase SQL Editor first.' : error.message; return }
  const x = data as any
  today.value = x.today; queue.value = x.queue || []; done.value = x.done || []
  for (const p of queue.value) if (!fm[p.id]) fm[p.id] = { on: x.today, amount: Number(p.amount), ref: p.bank_ref || '' }
}
async function clear(p: any) {
  const f = fm[p.id]!
  if (!await askYes(`Confirm that ¥${Number(f.amount).toLocaleString('en-US')} from ${p.party} reached the Japan account on ${omDay(f.on)}, bank reference ${f.ref}? Check it against the bank statement first.`, { title: 'Confirm cleared', ok: 'Confirm' })) return
  busy.value = p.id; err.value = ''; msg.value = ''
  const { data, error } = await db.rpc('settlement_clear', { p_payment: p.id, p_cleared_on: f.on, p_amount: Number(f.amount), p_bank_ref: f.ref })
  busy.value = ''
  if (error) { err.value = error.message; return }
  msg.value = `Cleared. Receipt ${data}. The dealer is told.`
  await load()
}
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
onMounted(load)
</script>

<style scoped>
.sum { display: flex; gap: 14px; align-items: baseline; flex-wrap: wrap; margin-bottom: 12px; }
.sum b { font-size: 22px; }
.item { margin-bottom: 12px; }
.head { display: flex; justify-content: space-between; gap: 12px; align-items: flex-start; }
.who, .amt { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.amt { text-align: right; } .amt b { font-size: 20px; }
.meta { display: flex; flex-wrap: wrap; gap: 4px 14px; margin: 6px 0 12px; align-items: center; }
.parts { display: flex; flex-wrap: wrap; gap: 4px 14px; margin: 0 0 12px; padding: 8px 10px; border: 1px solid var(--line); border-radius: 8px; }
.warn { color: var(--warn); margin: 0 0 8px; }
.grp { font-size: 13px; color: var(--mu); margin: 18px 0 6px; }
.drow { display: grid; grid-template-columns: minmax(0, 1fr) auto auto; gap: 12px; align-items: center; padding: 10px 0; border-top: 1px solid var(--line); }
.drow:first-of-type { border-top: 0; }
.linkbtn { background: none; border: 0; color: var(--ac); cursor: pointer; padding: 0; font: inherit; text-decoration: underline; }
</style>
