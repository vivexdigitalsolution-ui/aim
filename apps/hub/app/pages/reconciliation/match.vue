<template>
  <div class="om mt">
    <BackLink :to="'/reconciliation' + (acct ? '?a=' + acct : '')">Bank reconciliation</BackLink>
    <h1>Match side by side</h1>
    <p class="sub">Left: money that really arrived, from the bank statement. Right: what the dealers told us they sent, and refunds recorded with their receipt. Pick a bank line, tick what it pays, then reconcile. The statement date and amount are used, so nothing is typed.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div v-if="banks.length" class="accts" role="tablist" aria-label="Bank account">
        <button v-for="b in banks" :key="b.id" type="button" role="tab" :aria-selected="b.id === acct" :class="{ on: b.id === acct }" @click="pickAcct(b.id)"><b>{{ b.nickname }}</b><span class="muted small">{{ b.account_no }}</span></button>
      </div>
      <p v-if="!banks.length" class="card muted">There is no bank account yet. An admin adds one in Company profile, Bank.</p>
      <template v-else>
        <div class="tabs" role="tablist">
          <button role="tab" :aria-selected="tab === 'open'" :class="{ on: tab === 'open' }" @click="tab = 'open'">Unmatched <span class="n">{{ openLines.length }}</span></button>
          <button role="tab" :aria-selected="tab === 'done'" :class="{ on: tab === 'done' }" @click="tab = 'done'; ensure('done')">Matched <span class="n">{{ doneLines === null ? '…' : doneLines.length }}</span></button>
          <button role="tab" :aria-selected="tab === 'out'" :class="{ on: tab === 'out' }" @click="tab = 'out'; ensure('out')">Money out <span class="n">{{ outLines === null ? '…' : outLines.length }}</span></button>
        </div>

        <!-- ── UNMATCHED: two sides ── -->
        <div v-if="tab === 'open'" class="mcols">
          <section class="mcol" aria-label="Bank statement lines">
            <h2>On the bank statement <span class="muted small">money in, not matched</span></h2>
            <p v-if="!openLines.length" class="card muted">{{ recon?.statements?.length ? 'Every line of money in on the statement is matched.' : 'No statement uploaded for this account yet.' }} <NuxtLink :to="'/reconciliation/upload?a=' + acct" class="ac">Upload a statement</NuxtLink></p>
            <div class="stack">
              <article v-for="l in openLines" :key="l.id" class="item line" :class="{ sel: line?.id === l.id }" @click="choose(l)">
                <div class="r1"><span class="sdate">{{ omDay(l.tx_date) }}</span><b class="amt">{{ yen(l.in_amt) }}</b></div>
                <div class="sdesc">{{ l.description }}</div>
                <div v-if="l.fee" class="muted small">Bank charge for this transfer: {{ yen(l.fee) }} (becomes a cost of the car)</div>
                <div v-if="line?.id === l.id" class="rowbtn"><button type="button" class="linkbtn small" @click.stop="setAside(l)">Not a dealer payment or refund: set aside</button></div>
                <div v-else-if="hint(l)" class="muted small hint">{{ hint(l) }}</div>
              </article>
            </div>
          </section>

          <section class="mcol" aria-label="Dealer transfers">
            <h2>Dealer transfers <span class="muted small">told us, waiting for the bank</span></h2>
            <p v-if="!groups.length && !waitingRefunds.length" class="card muted">Nothing is waiting for this account.</p>
            <p v-if="!groups.length && waitingRefunds.length" class="muted small">No dealer transfer is waiting.</p>
            <p v-else-if="groups.length && !line" class="muted small">Choose a bank line on the left. Suggestions are shown first.</p>
            <div class="stack">
              <article v-for="g in sortedGroups" :key="g.key" class="item rec" :class="{ sel: picked[g.key], sug: line && g.total === Number(line.in_amt) }" @click="toggle(g)">
                <label class="ck" @click.stop><input type="checkbox" :checked="!!picked[g.key]" :disabled="!line" :aria-label="'Pick ' + g.party" @change="toggle(g)" /></label>
                <div class="r1"><b class="who">{{ g.party }}</b><b class="amt">{{ yen(g.total) }}</b></div>
                <div class="muted small">{{ g.parts.map((w: any) => w.no + ' ' + omWhat[w.kind]).join(' + ') }}<template v-if="g.parts.length > 1"> · one transfer paying {{ g.parts.length }} invoices</template></div>
                <div class="muted small">Dealer sent {{ omDay(g.transfer_on) }}<template v-if="g.car"> · {{ g.car }}</template><template v-if="g.bank_ref"> · ref {{ g.bank_ref }}</template></div>
                <div v-if="line && g.total === Number(line.in_amt)" class="tagsug">Same amount</div>
                <button v-if="g.slip_path" type="button" class="linkbtn small" @click.stop="view(g.slip_path)">View slip</button>
              </article>
            </div>
            <template v-if="waitingRefunds.length">
              <h2 class="rfh">Refunds <span class="muted small">recorded with a receipt, waiting for the bank</span></h2>
              <div class="stack">
                <article v-for="x in waitingRefunds" :key="x.id" class="item rec" :class="{ sel: pickedRefund?.id === x.id, sug: line && Number(x.amount) === Number(line.in_amt) }" @click="toggleRefund(x)">
                  <label class="ck" @click.stop><input type="checkbox" :checked="pickedRefund?.id === x.id" :disabled="!line" :aria-label="'Pick ' + x.no" @change="toggleRefund(x)" /></label>
                  <div class="r1"><b class="who">{{ x.payer }}</b><b class="amt">{{ yen(x.amount) }}</b></div>
                  <div class="muted small">{{ x.no }} · {{ carsOf(x) }} · received {{ omDay(x.received_on) }}</div>
                  <div v-if="line && Number(x.amount) === Number(line.in_amt)" class="tagsug">Same amount</div>
                  <button type="button" class="linkbtn small" @click.stop="viewReceipt(x.file_path)">View receipt</button>
                </article>
              </div>
            </template>
          </section>
        </div>

        <div v-if="tab === 'open'" class="actbar" :class="{ on: !!line }">
          <template v-if="line">
            <div class="sum">
              <span>Bank <b>{{ yen(line.in_amt) }}</b></span>
              <span>Records <b>{{ yen(pickedTotal) }}</b></span>
              <span class="res" :class="resCls">{{ resText }}</span>
            </div>
            <button class="btn omb" :disabled="!(pickedIds.length || (pickedRefund && gap === 0)) || !!busy" @click="reconcile">{{ busy ? 'Reconciling ...' : 'Reconcile' }}</button>
          </template>
          <span v-else class="muted small">Choose a bank line to start.</span>
        </div>

        <!-- ── MATCHED ── -->
        <template v-else-if="tab === 'done'">
          <p v-if="doneLines === null" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</p>
          <p v-else-if="!doneLines.length" class="card muted">Nothing matched in the last 90 days.</p>
          <div class="stack wide">
            <article v-for="l in doneLines" :key="l.id" class="item line">
              <div class="r1"><span class="sdate">{{ omDay(l.tx_date) }}</span><b class="amt">{{ yen(l.in_amt) }}</b></div>
              <div class="sdesc">{{ l.description }}</div>
              <div v-if="l.status === 'ignored'" class="muted small">Set aside: {{ l.note }}<template v-if="l.matched_name"> · {{ l.matched_name }}</template> <button type="button" class="linkbtn small" @click="reopen(l)">Reopen</button></div>
              <div v-for="m in l.matches" :key="m.payment_id" class="muted small">→ {{ m.party }} · {{ m.no }} {{ omWhat[m.kind] }} {{ yen(m.amount) }}<template v-if="m.receipt_no"> · {{ m.receipt_no }}</template></div>
              <div v-if="refundOf(l)" class="muted small">→ {{ l.note }} · {{ carsOf(refundOf(l)) }} <button type="button" class="linkbtn small" :disabled="busy" @click="unmatchRefund(refundOf(l))">Undo</button></div>
              <div v-if="l.fee" class="muted small">Bank charge {{ yen(l.fee) }} booked as a cost</div>
              <div v-if="l.matched_name && l.status === 'matched'" class="muted small">Matched by {{ l.matched_name }}</div>
            </article>
          </div>
        </template>

        <!-- ── MONEY OUT ── -->
        <template v-else>
          <p class="muted small">Money that left the account. Match each transfer to the payment recorded on the Payables page: its invoices are then cleared and the bank charge becomes a cost of the cars.</p>
          <p v-if="outLines === null" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</p>
          <p v-else-if="!outLines.length" class="card muted">No money out in the last 120 days.</p>
          <div class="stack wide">
            <article v-for="l in outLines" :key="l.id" class="item line out">
              <div class="r1"><span class="sdate">{{ omDay(l.tx_date) }}</span><b class="amt neg">−{{ yen(l.out_amt) }}</b></div>
              <div class="sdesc">{{ l.description }}</div>
              <div v-if="l.payment" class="muted small">Matched: payment to {{ l.payment.payee }}<template v-if="l.payment.reference"> · ref {{ l.payment.reference }}</template>
                <button type="button" class="ac small mlink" :disabled="busy" @click="unmatchOut(l.payment.id)">Undo</button></div>
              <div v-else-if="l.status !== 'open'" class="muted small">{{ l.note || 'Set aside' }}</div>
              <template v-else-if="!l.charge_for">
                <button v-if="outSel !== l.id" type="button" class="ac small mlink" @click="outSel = l.id">Match to a payment →</button>
                <div v-else class="mpick">
                  <p v-if="!outPays.length" class="muted small">No payment is waiting for this account. Record the payment on the Payables page first.</p>
                  <button v-for="x in outPays" :key="x.id" type="button" class="mpay" :class="{ hit: x.amount === l.out_amt || x.amount + x.fee === l.out_amt }" :disabled="busy" @click="matchOut(l, x)">
                    <span><b>{{ x.payee }}</b><span class="muted small">{{ x.invoices }} · sent {{ omDay(x.paid_on) }}<template v-if="x.reference"> · ref {{ x.reference }}</template></span></span>
                    <span class="r"><b>{{ yen(x.amount) }}</b><span v-if="x.fee" class="muted small">+ fee {{ yen(x.fee) }}</span></span></button>
                  <button type="button" class="ac small mlink" @click="outSel = ''">Cancel</button>
                </div>
              </template>
            </article>
          </div>
        </template>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omWhat, omOpenFile } from '../../../../../packages/base/app/utils/orderMoney'
import { payFileOpen } from '../../../../../packages/base/app/utils/payFile'
const db = useDb(), route = useRoute(), router = useRouter()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false)
const banks = ref<any[]>([]), acct = ref(''), recon = ref<any>(null), openLines = ref<any[]>([]), doneLines = ref<any[] | null>(null), outLines = ref<any[] | null>(null)
const outSel = ref(''), outPays = ref<any[]>([])
const tab = ref<'open' | 'done' | 'out'>('open'), line = ref<any>(null), picked = ref<Record<string, boolean>>({})
// refunds that came back, recorded with their receipt: one receipt is one bank line
const refunds = ref<any[]>([]), pickedRefund = ref<any>(null)
const waitingRefunds = computed(() => refunds.value.filter((x) => x.status === 'recorded' && x.bank_account_id === acct.value))
const refundOf = (l: any) => refunds.value.find((x) => x.status === 'cleared' && x.bank_line_id === l.id) || null
const carsOf = (x: any) => [...new Set((x.lines || []).map((l: any) => l.car))].join(', ')
function toggleRefund(x: any) { if (!line.value) return; pickedRefund.value = pickedRefund.value?.id === x.id ? null : x; picked.value = {} }

// our records, one item per transfer (a combined transfer is one item that pays several invoices)
const groups = computed(() => {
  const m = new Map<string, any>()
  for (const r of recon.value?.records || []) {
    const k = r.transfer_group || r.id
    const g = m.get(k) || { key: k, ids: [] as string[], parts: [] as any[], total: 0, party: r.party, transfer_on: r.transfer_on, car: r.car, bank_ref: r.bank_ref, slip_path: r.slip_path }
    g.ids.push(r.id); g.parts.push({ no: r.no, kind: r.kind, amount: Number(r.amount) }); g.total += Number(r.amount)
    m.set(k, g)
  }
  return [...m.values()]
})
const dayGap = (a: string, b: string) => Math.abs(Date.parse(String(a).slice(0, 10)) - Date.parse(String(b).slice(0, 10))) / 86400000
const sortedGroups = computed(() => {
  const l = line.value
  if (!l) return groups.value
  const score = (g: any) => (g.total === Number(l.in_amt) ? 0 : 1000) + (String(g.transfer_on).slice(0, 10) > String(l.tx_date).slice(0, 10) ? 500 : 0) + dayGap(g.transfer_on, l.tx_date)
  return [...groups.value].sort((a, b) => score(a) - score(b))
})
const pickedGroups = computed(() => groups.value.filter((g) => picked.value[g.key]))
const pickedIds = computed(() => pickedGroups.value.flatMap((g) => g.ids))
const pickedTotal = computed(() => (pickedRefund.value ? Number(pickedRefund.value.amount) : pickedGroups.value.reduce((a, g) => a + g.total, 0)))
const gap = computed(() => (line.value ? Number(line.value.in_amt) - pickedTotal.value : 0))
const resText = computed(() => (!pickedIds.value.length && !pickedRefund.value ? 'Tick what this money pays' : gap.value === 0 ? '✓ Matches' : gap.value < 0 ? 'Short ' + yen(-gap.value) : 'Over ' + yen(gap.value)))
const resCls = computed(() => (!pickedIds.value.length && !pickedRefund.value ? '' : gap.value === 0 ? 'good' : 'warnc'))
const hint = (l: any) => { if (waitingRefunds.value.some((x) => Number(x.amount) === Number(l.in_amt))) return 'A refund of the same amount is waiting'; const n = groups.value.filter((g) => g.total === Number(l.in_amt)).length; return n === 1 ? 'A dealer transfer of the same amount is waiting' : n > 1 ? n + ' dealer transfers of the same amount are waiting' : '' }

function choose(l: any) {
  line.value = l; picked.value = {}; pickedRefund.value = null
  const back = waitingRefunds.value.filter((x) => Number(x.amount) === Number(l.in_amt))
  if (back.length === 1 && !groups.value.some((g) => g.total === Number(l.in_amt))) { pickedRefund.value = back[0]; return }
  const same = groups.value.filter((g) => g.total === Number(l.in_amt))
  if (same.length === 1) picked.value = { [same[0].key]: true }      // exactly one with the same amount: ready to reconcile

}
function toggle(g: any) { if (!line.value) return; pickedRefund.value = null; picked.value = { ...picked.value, [g.key]: !picked.value[g.key] } }

async function loadAll() {
  err.value = ''
  const [r, l] = await Promise.all([db.rpc('bank_recon_data', { p_account: acct.value }), db.rpc('bank_lines_list', { p_account: acct.value, p_view: 'in_open' })])
  if (r.error || l.error) { err.value = (r.error || l.error)!.message; return }
  recon.value = r.data; openLines.value = (l.data as any[]) || []
  const x = await db.rpc('refund_receipts_list'); refunds.value = x.error ? [] : (x.data as any[]) || []; pickedRefund.value = null
  doneLines.value = null; outLines.value = null
  if (line.value && !openLines.value.some((x) => x.id === line.value.id)) { line.value = null; picked.value = {} }
}
async function ensure(v: 'done' | 'out') {
  if (v === 'done' && doneLines.value === null) { const r = await db.rpc('bank_lines_list', { p_account: acct.value, p_view: 'in_done' }); if (r.error) err.value = r.error.message; else doneLines.value = (r.data as any[]) || [] }
  if (v === 'out' && outLines.value === null) { const [r, w] = await Promise.all([db.rpc('pay_out_lines', { p_account: acct.value }), db.rpc('pay_open_payments', { p_account: acct.value })]); if (r.error || w.error) err.value = /pay_out_lines|pay_open_payments/.test((r.error || w.error)!.message) ? 'Run supabase/migrations/144_payments_out.sql in the Supabase SQL Editor first.' : (r.error || w.error)!.message; else { outLines.value = (r.data as any[]) || []; outPays.value = (w.data as any[]) || [] } }
}
async function pickAcct(id: string) { acct.value = id; router.replace({ query: { a: id } }); line.value = null; picked.value = {}; pickedRefund.value = null; msg.value = ''; await loadAll(); if (tab.value !== 'open') await ensure(tab.value) }
async function matchOut(l: any, x: any) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc('pay_bank_match', { p_line: l.id, p_payment: x.id })
  busy.value = false
  if (error) { err.value = error.message; return }
  msg.value = `Matched ${yen(l.out_amt)} to the payment to ${x.payee}. Its invoices are cleared.`; outSel.value = ''
  outLines.value = null; await ensure('out')
}
async function unmatchOut(id: string) {
  if (!(await askYes('Undo this match? The payment goes back to waiting for the bank, and the bank charge cost is removed.', { ok: 'Undo match', danger: true }))) return
  busy.value = true; err.value = ''
  const { error } = await db.rpc('pay_bank_unmatch', { p_payment: id })
  busy.value = false
  if (error) { err.value = error.message; return }
  outLines.value = null; await ensure('out')
}
async function unmatchRefund(x: any) {
  if (!(await askYes(`Undo this match? The refunds of ${x.no} go back to waiting for the bank.`, { ok: 'Undo match', danger: true }))) return
  busy.value = true; err.value = ''
  const { error } = await db.rpc('refund_bank_unmatch', { p_receipt: x.id })
  busy.value = false
  if (error) { err.value = error.message; return }
  await loadAll(); await ensure('done')
}
async function viewReceipt(path: string) { try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
async function reconcile() {
  const l = line.value
  if (l && pickedRefund.value) {
    const x = pickedRefund.value
    busy.value = true; err.value = ''; msg.value = ''
    const { error } = await db.rpc('refund_bank_match', { p_line: l.id, p_receipt: x.id })
    busy.value = false
    if (error) { err.value = error.message; return }
    msg.value = `Reconciled ${yen(l.in_amt)} from ${omDay(l.tx_date)}: refund ${x.no} from ${x.payer}.`
    line.value = null; await loadAll(); return
  }
  if (!l || !pickedIds.value.length) return
  if (gap.value !== 0 && !await askYes(`The bank shows ${yen(l.in_amt)} but the dealer transfers add up to ${yen(pickedTotal.value)} (${gap.value < 0 ? 'short ' + yen(-gap.value) + ', the rest stays outstanding on the invoice' : 'over ' + yen(gap.value) + ', the extra is added to the first record'}). Reconcile with the bank amount?`, { title: 'Amount differs', ok: 'Reconcile' })) return
  busy.value = true; err.value = ''; msg.value = ''
  const { data, error } = await db.rpc('bank_match', { p_line: l.id, p_payments: pickedIds.value })
  busy.value = false
  if (error) { err.value = error.message; return }
  msg.value = `Reconciled ${yen(l.in_amt)} from ${omDay(l.tx_date)}. Receipt ${data}.${l.fee ? ' The bank charge of ' + yen(l.fee) + ' is booked as a car cost.' : ''} The dealer is told.`
  line.value = null; picked.value = {}
  await loadAll()
}
async function setAside(l: any) {
  const why = await askText('What is this money? It will not be matched to a dealer.', { title: 'Set aside', ok: 'Set aside', label: 'What it is' })
  if (!why) return
  const { error } = await db.rpc('bank_line_mark', { p_line: l.id, p_note: why })
  if (error) { err.value = error.message; return }
  line.value = null; await loadAll()
}
async function reopen(l: any) { const { error } = await db.rpc('bank_line_reopen', { p_line: l.id }); if (error) { err.value = error.message; return } await loadAll(); await ensure('done') }
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }

onMounted(async () => {
  const b = await db.rpc('bank_accounts_list')
  if (b.error) err.value = b.error.message
  banks.value = ((b.data as any[]) || []).filter((x) => x.active)
  acct.value = banks.value.find((x) => x.id === route.query.a)?.id || banks.value.find((x) => x.is_default)?.id || banks.value[0]?.id || ''
  if (acct.value) await loadAll()
  loading.value = false
})
</script>

<style scoped>
.accts { display: flex; gap: 8px; overflow-x: auto; overflow-y: hidden; padding-bottom: 4px; margin-bottom: 12px; }
.accts button { flex: 0 0 auto; display: flex; flex-direction: column; align-items: flex-start; gap: 1px; background: var(--s1); border: 1px solid var(--line); color: var(--tx); border-radius: 12px; padding: 9px 14px; cursor: pointer; font: inherit; text-align: left; min-height: 44px; }
.accts button.on { border-color: var(--ac); box-shadow: inset 0 0 0 1px var(--ac); }
.tabs { display: flex; gap: 4px; border-bottom: 1px solid var(--line); margin-bottom: 12px; overflow-x: auto; overflow-y: hidden; }
.tabs button { background: none; border: 0; color: var(--mu); padding: 9px 14px; cursor: pointer; font: inherit; border-bottom: 2px solid transparent; margin-bottom: -1px; white-space: nowrap; }
.tabs button.on { color: var(--tx); border-bottom-color: var(--ac); font-weight: 600; }
.n { background: var(--line); border-radius: 10px; padding: 1px 8px; font-size: 12px; margin-left: 4px; }
.mcols { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px; align-items: start; margin-bottom: 12px; }
.mcol h2 { font-size: 1rem; margin: 0 0 8px; display: flex; gap: 8px; align-items: baseline; flex-wrap: wrap; }
.stack { display: flex; flex-direction: column; gap: 8px; }
.stack.wide { max-width: 760px; margin-bottom: 20px; }
.item { position: relative; background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 12px 14px; display: flex; flex-direction: column; gap: 3px; min-width: 0; }
.item.line, .item.rec { cursor: pointer; }
.item:hover { border-color: var(--mu); }
.item.sel { border-color: var(--ac); box-shadow: inset 0 0 0 1px var(--ac); background: rgba(255, 107, 53, .07); }
.item.sug:not(.sel) { border-color: var(--ok); }
.r1 { display: flex; gap: 10px; justify-content: space-between; align-items: baseline; }
.rec .r1 { padding-left: 30px; } .rec > .muted, .rec > .linkbtn, .rec > .tagsug { padding-left: 30px; }
.sdate { font-size: 12px; color: var(--mu); } .amt { font-variant-numeric: tabular-nums; font-size: 1.1rem; } .neg { color: var(--bad); }
.who { overflow-wrap: anywhere; } .sdesc { overflow-wrap: anywhere; font-weight: 600; } .out .sdesc { font-weight: 400; }
.hint { color: var(--ok); }
.ck { position: absolute; top: 12px; left: 12px; display: grid; place-items: center; width: 22px; height: 22px; } .ck input { width: 18px; height: 18px; }
.tagsug { font-size: 12px; color: var(--ok); }
.linkbtn { background: none; border: 0; color: var(--ac); cursor: pointer; padding: 0; font: inherit; text-decoration: underline; text-align: left; align-self: flex-start; }
.rowbtn { margin-top: 4px; }
.actbar { position: sticky; bottom: 0; display: flex; gap: 12px; align-items: center; justify-content: space-between; flex-wrap: wrap; padding: 12px 14px; margin: 0 -2px; background: var(--bg, #14100e); border-top: 1px solid var(--line); z-index: 5; }
.sum { display: flex; gap: 14px; flex-wrap: wrap; align-items: baseline; } .sum b { font-variant-numeric: tabular-nums; }
.res { font-weight: 600; } .res.good { color: var(--ok); } .res.warnc { color: var(--warn); }
@media (max-width: 1000px) {
  .mcols { grid-template-columns: minmax(0, 1fr); gap: 20px; }
  .actbar .btn { flex: 1 1 100%; }
}
@media (max-width: 760px) {
  .actbar { bottom: calc(76px + env(safe-area-inset-bottom)); border: 1px solid var(--line); border-radius: 12px; margin: 0 0 12px; }
}
.rfh { margin-top: 16px !important; }
.mlink { background: none; border: 0; cursor: pointer; font: inherit; padding: 4px 0 }
.mpick { display: flex; flex-direction: column; gap: 6px; margin-top: 6px }
.mpay { display: flex; justify-content: space-between; gap: 12px; text-align: left; padding: 10px 12px; border: 1px solid var(--line, #333); border-radius: 10px; background: transparent; color: inherit; font: inherit; cursor: pointer }
.mpay.hit { border-color: var(--ok, #4fc27a); background: rgba(79, 194, 122, 0.08) }
.mpay span { display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere } .mpay .r { text-align: right }
</style>
