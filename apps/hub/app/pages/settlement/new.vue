<template>
  <div class="om nw">
    <BackLink to="/settlement">Settlement</BackLink>
    <h1 style="margin-top: 8px">{{ assignMode ? 'Assign the rest of a transfer' : 'New settlement' }}</h1>
    <p class="sub">{{ assignMode ? 'This transfer was saved with a part not yet assigned. Choose which invoices that money pays.' : 'Start from the money the dealer sent, then choose which invoices it pays. It stays floating until Accounts reconcile it from the bank statement.' }}</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else class="nwform" @submit.prevent="save">
      <!-- ── STEP 1: THE TRANSFER ── -->
      <div class="card">
        <h2><span class="step">1</span> The transfer</h2>
        <template v-if="assignMode && tr">
          <div class="omkv"><span>Dealer</span><b>{{ tr.party }}</b></div>
          <div class="omkv"><span>Sent</span><b>{{ omDay(tr.transfer_on) }}</b></div>
          <div class="omkv"><span>Settled to</span><b>{{ tr.bank || '—' }}</b></div>
          <div class="omkv"><span>Transfer</span><b>{{ money(tr.amount) }}</b></div>
          <div class="omkv"><span>Already assigned</span><b>{{ money(tr.assigned) }}</b></div>
          <div class="omkv total"><span>Still to assign</span><b>{{ money(tr.remaining) }}</b></div>
        </template>
        <div v-else class="omgrid">
          <label class="f omwide">Dealer
            <select v-model="dealerKey" required @change="onDealer"><option value="" disabled>Choose the dealer</option><option v-for="dl in dealers" :key="dl.key" :value="dl.key">{{ dl.name }} · {{ dl.orders.length }} unpaid invoice{{ dl.orders.length === 1 ? '' : 's' }}</option></select>
            <span v-if="!dealers.length" class="muted small">No dealer has an unpaid invoice.</span></label>
          <label class="f">Amount the dealer sent (¥)<OmNum v-model="f.amount" pre="¥" required /></label>
          <label class="f">Amount paid in {{ curLabel }} (optional)<OmNum v-model="f.sent_amount" :pre="curLabel" /><span class="muted small">As printed on the slip.</span></label>
          <label class="f">Date the dealer transferred<input v-model="f.transfer_on" type="date" :max="today" required /></label>
          <label class="f">Settled to (our bank account)<select v-model="f.bank_account_id" :required="banks.length > 0"><option v-for="b in banks" :key="b.id" :value="b.id">{{ b.nickname }} · {{ b.account_no }}{{ b.is_default ? ' (default)' : '' }}</option></select></label>
          <label class="f">Dealer’s reference (optional)<input v-model="f.bank_ref" /></label>
          <label class="f">Note (optional)<input v-model="f.note" /></label>
          <label class="f omwide">Transfer slip (PDF or picture)<FileDrop v-model="file" accept="application/pdf,image/*" clearable /></label>
        </div>
      </div>

      <!-- ── STEP 2: WHAT IT SETTLES ── -->
      <div class="card">
        <div class="nwhead">
          <h2><span class="step">2</span> What does it settle?</h2>
          <button v-if="groups.length" type="button" class="btn ghost sm" @click="fillOldest">Fill oldest due first</button>
        </div>
        <p v-if="!dealerKey && !assignMode" class="muted">Choose the dealer first.</p>
        <p v-else-if="!groups.length" class="muted">This dealer has no unpaid invoice. The money can still be saved and assigned later.</p>
        <template v-else>
          <p class="muted small">Tick what the money pays. The amount fills in and you can change it. Leave everything unticked to save the transfer now and assign it later.</p>
          <div v-for="g in groups" :key="g.o.id" class="nwinv">
            <div class="nwinvh">
              <span class="nwwho"><b>{{ g.o.no }}</b><span class="muted small">{{ g.o.car }}<template v-if="g.o.invoice_no"> · invoice {{ g.o.invoice_no }}</template></span></span>
              <span class="nwstat small"><span class="muted">Still to receive</span> <b :class="{ bad: g.o.late_days > 0 }">{{ money(g.o.outstanding) }}</b><span v-if="g.o.late_days > 0" class="chip bad">{{ g.o.late_days }} days late</span></span>
            </div>
            <label v-for="r in g.rows" :key="r.key" class="nwrow" :class="{ on: pick[r.key] }">
              <input v-model="pick[r.key]" type="checkbox" @change="onTick(r)" />
              <span class="nwwhat"><b>{{ r.name }}</b><span class="muted small"><template v-if="r.due">due {{ omDay(r.due) }} · </template>open {{ money(r.open) }}</span></span>
              <OmNum v-model="amt[r.key]" pre="¥" :disabled="!pick[r.key]" :aria-label="'Amount for ' + g.o.no + ' ' + r.name" @click.stop />
            </label>
            <div v-if="oth[g.o.id]" class="nwrow nwother" :class="{ on: Number(oth[g.o.id]?.amt) > 0 }">
              <span></span>
              <span class="nwwhat"><select v-model="oth[g.o.id].kind" aria-label="Other payment or penalty"><option value="other">Other payment</option><option value="penalty">Penalty</option></select><span class="muted small">Not part of the deposit or balance{{ oth[g.o.id].kind === 'penalty' ? ' · kept apart from the invoice' : '' }}</span></span>
              <OmNum v-model="oth[g.o.id].amt" pre="¥" :aria-label="'Other amount for ' + g.o.no" />
            </div>
          </div>
        </template>
      </div>

      <!-- ── TOTAL AND SAVE ── -->
      <div class="card nwsum" :class="{ over: unassigned < 0 }">
        <div class="omkv"><span>Transfer</span><b>{{ money(total) }}</b></div>
        <div class="omkv"><span>Settled to invoices</span><b>{{ money(settled) }}</b></div>
        <div class="omkv total"><span>{{ unassigned < 0 ? 'Over the transfer by' : 'Not yet assigned' }}</span><b :class="unassigned < 0 ? 'bad' : unassigned > 0 ? 'warnc' : 'good'">{{ money(Math.abs(unassigned)) }}</b></div>
        <p v-if="needAmount" class="warnc small">Enter the amount the dealer sent in step 1. The ticked amounts add up to {{ money(settled) }}.</p>
        <p v-else-if="unassigned > 0 && settled > 0" class="muted small">The rest is saved as unassigned money. Assign it later from Settlement. It cannot be reconciled with the bank statement until all of it is assigned.</p>
        <p v-else-if="unassigned > 0" class="muted small">Nothing is ticked, so the whole transfer is saved as unassigned money.</p>
        <p v-else-if="unassigned < 0" class="bad small">The ticked amounts are more than the transfer. Lower one of them.</p>
        <div v-if="formErr" class="err" style="margin-bottom: 8px">{{ formErr }}</div>
        <div class="omrow omactions"><button class="btn omb" :disabled="busy || unassigned < 0 || needAmount">{{ assignMode ? 'Assign' : 'Save the settlement' }}</button><NuxtLink to="/settlement" class="btn ghost omb">Cancel</NuxtLink></div>
      </div>
    </form>
  </div>
</template>

<script setup lang="ts">
import { omDay, omToday, omUpload } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const route = useRoute()
const router = useRouter()
const money = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), err = ref(''), formErr = ref(''), busy = ref(false), file = ref<File | null>(null)
const orders = ref<any[]>([]), banks = ref<any[]>([]), today = ref(omToday())
const tr = ref<any>(null)
const assignMode = computed(() => !!route.query.t)
const dealerKey = ref('')
const f = reactive<any>({ amount: '' as number | '', sent_amount: '' as number | '', transfer_on: omToday(), bank_account_id: '', bank_ref: '', note: '' })
const cur = ref('MYR'), curLabel = computed(() => (cur.value === 'MYR' ? 'RM' : cur.value))
const pick = reactive<Record<string, boolean>>({}), amt = reactive<Record<string, number | ''>>({}), oth = reactive<Record<string, { kind: string; amt: number | '' }>>({})

const keyOf = (o: any) => (o.ap_id ? 'a:' + o.ap_id : 'n:' + o.party_name)
const dealers = computed(() => {
  const m = new Map<string, { key: string; ap_id: string | null; name: string; orders: any[] }>()
  for (const o of orders.value) { const k = keyOf(o); if (!m.has(k)) m.set(k, { key: k, ap_id: o.ap_id || null, name: o.party_name, orders: [] }); m.get(k)!.orders.push(o) }
  return [...m.values()].sort((a, b) => a.name.localeCompare(b.name))
})
const dealer = computed(() => dealers.value.find((d) => d.key === dealerKey.value) || null)

// what is still open on an invoice once cleared and floating money are taken off (the same rule the invoice page uses)
const openFrom = (depLeft: number, outstanding: number, floating: number) => ({ deposit: Math.max(depLeft - floating, 0), balance: Math.max(outstanding - depLeft - Math.max(floating - depLeft, 0), 0), full: Math.max(outstanding - floating, 0) })
const groups = computed(() => (dealer.value?.orders || []).map((o) => {
  const op = openFrom(Number(o.deposit_left) || 0, Number(o.outstanding) || 0, Number(o.floating) || 0)
  const rows: { key: string; kind: string; name: string; open: number; due: string | null }[] = []
  if (op.deposit > 0) rows.push({ key: o.id + ':deposit', kind: 'deposit', name: 'Deposit', open: op.deposit, due: o.deposit_due })
  if (op.balance > 0) rows.push({ key: o.id + ':balance', kind: 'balance', name: 'Balance', open: op.balance, due: o.balance_due })
  if (!rows.length && op.full > 0) rows.push({ key: o.id + ':balance', kind: 'balance', name: 'Full payment', open: op.full, due: o.next_due })
  return { o, rows }
}))
const allRows = computed(() => groups.value.flatMap((g) => g.rows.map((r) => ({ ...r, order_id: g.o.id }))))
const total = computed(() => (assignMode.value ? Number(tr.value?.remaining) || 0 : Number(f.amount) || 0))
const lines = computed(() => {
  const out: { order_id: string; kind: string; amount: number }[] = []
  for (const r of allRows.value) if (pick[r.key] && Number(amt[r.key]) > 0) out.push({ order_id: r.order_id, kind: r.kind, amount: Number(amt[r.key]) })
  for (const g of groups.value) { const x = oth[g.o.id]; if (x && Number(x.amt) > 0) out.push({ order_id: g.o.id, kind: x.kind, amount: Number(x.amt) }) }
  return out
})
const settled = computed(() => lines.value.reduce((a, l) => a + l.amount, 0))
const unassigned = computed(() => (total.value > 0 ? total.value - settled.value : 0))
const needAmount = computed(() => !assignMode.value && !(total.value > 0) && settled.value > 0)

function ensure() { for (const g of groups.value) { if (!oth[g.o.id]) oth[g.o.id] = { kind: 'other', amt: '' } } }
const left = (except?: string) => Math.max(total.value - lines.value.filter((l) => (except ? l.order_id + ':' + l.kind !== except : true)).reduce((a, l) => a + l.amount, 0), 0)
function onTick(r: any) {
  if (pick[r.key]) { amt[r.key] = ''; const room = total.value > 0 ? Math.min(r.open, left()) : r.open; amt[r.key] = room > 0 ? room : r.open }
  else amt[r.key] = ''
}
function fillOldest() {
  for (const r of allRows.value) { pick[r.key] = false; amt[r.key] = '' }
  let room = total.value > 0 ? total.value : Infinity
  for (const g of groups.value) { const x = oth[g.o.id]; if (x) room -= Number(x.amt) || 0 }
  const sorted = [...allRows.value].sort((a, b) => String(a.due || '9999').localeCompare(String(b.due || '9999')))
  for (const r of sorted) { if (room <= 0) break; const a = Math.min(r.open, room); pick[r.key] = true; amt[r.key] = a; room -= a }
}
async function onDealer() {
  for (const k of Object.keys(pick)) { pick[k] = false; amt[k] = '' }
  ensure()
  const o = dealer.value?.orders[0]
  if (o) { const e = await db.rpc('settlement_payments', { p_order: o.id }); cur.value = (e.data as any)?.currency || 'MYR' }
}

async function load() {
  const [l, u, bl] = await Promise.all([db.rpc('settlement_list'), db.rpc('settlement_unassigned'), db.rpc('bank_accounts_list')])
  loading.value = false
  const e = l.error || bl.error
  if (e) { err.value = e.message; return }
  orders.value = (l.data as any)?.orders || []
  today.value = (l.data as any)?.today || omToday()
  banks.value = ((bl.data as any[]) || []).filter((b) => b.active)
  f.bank_account_id = banks.value.find((b) => b.is_default)?.id || banks.value[0]?.id || ''
  if (route.query.t) {
    tr.value = (((u.data as any[]) || []).find((x) => x.id === route.query.t)) || null
    if (!tr.value) { err.value = 'This transfer has nothing left to assign.'; return }
    dealerKey.value = tr.value.ap_id ? 'a:' + tr.value.ap_id : 'n:' + tr.value.party
    cur.value = tr.value.sent_currency || 'MYR'
    ensure(); return
  }
  const pre = orders.value.find((o) => o.id === route.query.order)
  if (pre) { dealerKey.value = keyOf(pre); await onDealer(); const r = allRows.value.find((x) => x.order_id === pre.id); if (r) { pick[r.key] = true; amt[r.key] = r.open } }
}
async function save() {
  busy.value = true; formErr.value = ''
  try {
    if (!lines.value.length && assignMode.value) throw new Error('Tick at least one invoice to assign')
    if (assignMode.value) {
      const { error } = await db.rpc('settlement_assign', { p_transfer: tr.value.id, p_lines: lines.value })
      if (error) throw error
    } else {
      if (!dealer.value) throw new Error('Choose the dealer')
      if (!file.value) throw new Error('Choose the dealer’s transfer slip (PDF or picture)')
      const slip = await omUpload(db, dealer.value.ap_id || 'dealer', lines.value[0]?.order_id || dealer.value.orders[0]?.id || 'transfer', file.value)
      const p = { ap_id: dealer.value.ap_id, party_name: dealer.value.name, transfer_on: f.transfer_on, bank_account_id: f.bank_account_id || null, amount: f.amount, sent_amount: f.sent_amount === '' ? null : f.sent_amount, bank_ref: f.bank_ref, note: f.note, slip_path: slip, lines: lines.value }
      const { error } = await db.rpc('settlement_new', { p })
      if (error) throw error
    }
    await router.push('/settlement?saved=1')
  } catch (e: any) { formErr.value = e.message } finally { busy.value = false }
}
onMounted(load)
</script>

<style scoped>
.nwform { display: grid; gap: 14px; max-width: 880px; }
.step { display: inline-grid; place-items: center; width: 22px; height: 22px; border-radius: 50%; background: var(--ac); color: #fff; font-size: 12px; margin-right: 8px; vertical-align: 2px; }
.nwhead { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap; }
.nwinv { border-top: 1px solid var(--line); margin-top: 12px; padding-top: 10px; }
.nwinvh { display: flex; justify-content: space-between; align-items: baseline; gap: 10px; flex-wrap: wrap; margin-bottom: 6px; }
.nwwho, .nwwhat { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.nwstat { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
.nwrow { display: grid; grid-template-columns: 24px minmax(0, 1fr) 160px; gap: 12px; align-items: center; padding: 10px 12px; border: 1px solid var(--line); border-radius: 10px; margin-top: 8px; cursor: pointer; }
.nwrow.on { border-color: var(--ac); background: rgba(255, 107, 53, .07); }
.nwrow input[type=checkbox] { width: 18px; height: 18px; }
.nwother { cursor: default; }
.nwother select { width: auto; max-width: 220px; }
.nwsum { position: sticky; bottom: 12px; z-index: 2; }
.nwsum.over { border-color: var(--bad); }
.bad { color: var(--bad); } .good { color: var(--ok); } .warnc { color: var(--warn); }
@media (max-width: 760px) {
  .nwrow { grid-template-columns: 24px minmax(0, 1fr); }
  .nwrow > :last-child { grid-column: 2; }
  .nwsum { position: static; }
}
</style>
