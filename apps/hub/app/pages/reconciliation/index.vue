<template>
  <div class="om rec">
    <h1>Bank reconciliation</h1>
    <p class="sub">Upload the bank statement and match it side by side with what the dealers sent, or type each line by hand. Only reconciled money counts as received.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div v-if="banks.length" class="accts" role="tablist" aria-label="Bank account">
        <button v-for="b in banks" :key="b.id" type="button" role="tab" :aria-selected="b.id === acct" :class="{ on: b.id === acct }" @click="pickAcct(b.id)"><b>{{ b.nickname }}</b><span class="muted small">{{ b.account_no }}<template v-if="b.waiting_n"> · {{ b.waiting_n }} waiting</template></span></button>
      </div>

      <div class="tiles">
        <div class="card tile"><span class="muted small">To reconcile</span><b>{{ yen(total) }}</b><span class="muted small">{{ queue.length }} transfer{{ queue.length === 1 ? '' : 's' }}</span></div>
        <div class="card tile" :class="{ warnt: oldest > 7 }"><span class="muted small">Oldest waiting</span><b>{{ queue.length ? oldest + (oldest === 1 ? ' day' : ' days') : '—' }}</b><span class="muted small">since the dealer sent it</span></div>
        <div v-if="recon" class="card tile" :class="{ warnt: recon.lines_open > 0 }"><span class="muted small">Bank lines not matched</span><b>{{ yen(recon.lines_open_total) }}</b><span class="muted small">{{ recon.lines_open }} line{{ recon.lines_open === 1 ? '' : 's' }} of money in · statement {{ recon.covers_to ? 'to ' + omDay(recon.covers_to) : 'not uploaded yet' }}</span></div>
        <div class="card tile"><span class="muted small">Reconciled, last 30 days</span><b>{{ yen(done30) }}</b><span class="muted small">{{ done30n }} line{{ done30n === 1 ? '' : 's' }}</span></div>
      </div>

      <div v-if="acct" class="goes">
        <NuxtLink :to="'/reconciliation/match?a=' + acct" class="btn omb">Match side by side</NuxtLink>
        <NuxtLink :to="'/reconciliation/upload?a=' + acct" class="btn ghost omb">Upload a statement</NuxtLink>
      </div>

      <div class="bar">
        <div class="tabs" role="tablist"><button role="tab" :aria-selected="tab === 'todo'" :class="{ on: tab === 'todo' }" @click="tab = 'todo'">To reconcile <span class="n">{{ queue.length }}</span></button><button role="tab" :aria-selected="tab === 'done'" :class="{ on: tab === 'done' }" @click="tab = 'done'">Reconciled <span class="n">{{ done.length }}</span></button><button v-if="recon" role="tab" :aria-selected="tab === 'stmts'" :class="{ on: tab === 'stmts' }" @click="tab = 'stmts'">Statements <span class="n">{{ recon.statements.length }}</span></button></div>
        <input v-if="tab !== 'stmts'" v-model="q" class="search" type="search" placeholder="Search dealer, invoice, reference or amount" aria-label="Search" />
      </div>

      <!-- ── TO RECONCILE ── -->
      <template v-if="tab === 'todo'">
        <div v-if="chosen.length" class="bulk card">
          <span><b>{{ chosen.length }}</b> selected · {{ yen(chosenTotal) }}</span>
          <span class="muted small">Each selected line is reconciled with the date, amount and reference typed on it.</span>
          <button class="btn omb" :disabled="!!busy" @click="reconcileMany">Reconcile {{ chosen.length }} selected</button>
          <button class="btn ghost omb" @click="picked = {}">Clear selection</button>
        </div>
        <p v-if="!queue.length" class="card muted">Nothing is waiting to be reconciled.</p>
        <p v-else-if="!shownQueue.length" class="card muted">No transfer matches “{{ q }}”.</p>
        <div v-if="shownQueue.length" class="tbl todo card">
          <div class="th">
            <label class="ck"><input type="checkbox" :checked="allPicked" aria-label="Select all shown" @change="pickAll(($event.target as HTMLInputElement).checked)" /></label>
            <span>Dealer and invoice</span><span>Dealer sent</span><span class="r">Expected</span><span>Statement date</span><span>Amount on statement</span><span>Bank reference</span><span>Result</span><span></span>
          </div>
          <div v-for="p in shownQueue" :key="p.id" class="tr" :class="{ hit: isHit(p), sel: picked[p.id] }">
            <label class="ck"><input v-model="picked[p.id]" type="checkbox" :aria-label="'Select ' + p.party" /></label>
            <div class="who" data-l="Dealer">
              <b>{{ p.party }}</b>
              <span class="muted small">{{ p.no }}<template v-if="p.invoice_no"> · invoice {{ p.invoice_no }}</template> · {{ omWhat[p.kind] }}</span>
              <span v-if="(p.parts || []).length > 1" class="muted small comb">One transfer paying {{ p.parts.length }} invoices: <template v-for="(w, i) in p.parts" :key="w.order_id + w.kind">{{ w.no }} {{ omWhat[w.kind] }} {{ yen(w.amount) }}<template v-if="i < p.parts.length - 1">, </template></template></span>
              <button v-if="p.slip_path" type="button" class="linkbtn small" @click="view(p.slip_path)">View slip</button>
            </div>
            <div data-l="Dealer sent" class="sent"><span>{{ omDay(p.transfer_on) }}</span><span class="age" :class="ageCls(p)">{{ ageText(p) }}</span><span v-if="p.sent_amount" class="muted small">{{ p.sent_currency }} {{ Number(p.sent_amount).toLocaleString('en-US') }}</span></div>
            <div data-l="Expected" class="r exp"><b>{{ yen(p.amount) }}</b></div>
            <div data-l="Statement date"><input v-model="fm[p.id].on" type="date" :min="String(p.transfer_on).slice(0, 10)" :max="today" aria-label="Date on the bank statement" /></div>
            <div data-l="Amount on statement"><OmNum v-model="fm[p.id].amount" pre="¥" aria-label="Amount on the bank statement" /></div>
            <div data-l="Bank reference"><input v-model="fm[p.id].ref" placeholder="Reference" aria-label="Bank reference from the statement" /></div>
            <div data-l="Result" class="res" :class="diffCls(p)">{{ diffText(p) }}</div>
            <div class="act"><button class="btn omb" :disabled="busy === p.id || !ready(p)" @click="reconcileOne(p)">Reconcile</button></div>
          </div>
        </div>
      </template>

      <!-- ── STATEMENTS ── -->
      <template v-else-if="tab === 'stmts'">
        <p v-if="!recon.statements.length" class="card muted">No statement uploaded for this account yet. Use <b>Upload a statement</b>.</p>
        <div v-else class="stlist">
          <article v-for="s in recon.statements" :key="s.id" class="card st">
            <div class="sttop"><b>{{ omDay(s.period_from) }} to {{ omDay(s.period_to) }}</b><span class="muted small">{{ s.file_name || 'statement' }} · uploaded {{ omDay(s.at) }}<template v-if="s.by"> by {{ s.by }}</template></span></div>
            <div class="stnums"><span><span class="muted small">Opening</span><b>{{ yen(s.opening) }}</b></span><span><span class="muted small">Money in</span><b>{{ yen(s.in_total) }}</b></span><span><span class="muted small">Money out</span><b>{{ yen(s.out_total) }}</b></span><span><span class="muted small">Closing</span><b>{{ yen(s.closing) }}</b></span><span><span class="muted small">Lines</span><b>{{ s.new_count }} new of {{ s.line_count }}</b></span></div>
            <button v-if="s.file_path" type="button" class="linkbtn small" @click="view(s.file_path)">View the statement file</button>
          </article>
        </div>
      </template>

      <!-- ── RECONCILED ── -->
      <template v-else>
        <div class="row between">
          <span class="muted small">{{ shownDone.length }} line{{ shownDone.length === 1 ? '' : 's' }} · {{ yen(shownDoneTotal) }}</span>
          <button class="btn ghost sm" :disabled="!shownDone.length" @click="exportCsv">Export CSV</button>
        </div>
        <p v-if="!shownDone.length" class="card muted">Nothing reconciled in the last 60 days{{ q ? ' matches your search' : '' }}.</p>
        <div v-else class="tbl card done">
          <div class="th"><span>Statement date</span><span>Dealer and invoice</span><span>Dealer sent</span><span>Bank reference</span><span>Receipt</span><span class="r">Amount</span><span></span></div>
          <div v-for="p in shownDone" :key="p.id" class="tr">
            <div data-l="Statement date">{{ omDay(p.cleared_on) }}</div>
            <div class="who" data-l="Dealer"><b>{{ p.party }}</b><span class="muted small">{{ p.no }} · {{ omWhat[p.kind] }}<template v-if="p.by"> · by {{ p.by }}</template></span></div>
            <div data-l="Dealer sent">{{ omDay(p.transfer_on) }}</div>
            <div data-l="Bank reference">{{ p.bank_ref || '—' }}</div>
            <div data-l="Receipt">{{ p.receipt_no || '—' }}</div>
            <div data-l="Amount" class="r"><b>{{ yen(p.amount) }}</b></div>
            <div class="act"><button v-if="p.slip_path" type="button" class="linkbtn" @click="view(p.slip_path)">Slip</button><NuxtLink :to="'/settlement/' + p.order_id" class="ac small">Open</NuxtLink></div>
          </div>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omWhat, omOpenFile } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const allQueue = ref<any[]>([]), allDone = ref<any[]>([]), banks = ref<any[]>([]), acct = ref(''), recon = ref<any>(null)
const route = useRoute(), router = useRouter()
const queue = computed(() => (acct.value ? allQueue.value.filter((p) => p.bank_account_id === acct.value) : allQueue.value))
const done = computed(() => (acct.value ? allDone.value.filter((p) => p.bank_account_id === acct.value) : allDone.value))
const today = ref(''), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(''), tab = ref<'todo' | 'done' | 'stmts'>('todo'), q = ref('')
const fm = reactive<Record<string, { on: string; amount: number | ''; ref: string }>>({})
const picked = ref<Record<string, boolean>>({})

const days = (a: string, b: string) => Math.max(Math.round((Date.parse(b.slice(0, 10)) - Date.parse(a.slice(0, 10))) / 86400000), 0)
const age = (p: any) => days(String(p.transfer_on), today.value)
const ageText = (p: any) => (age(p) === 0 ? 'today' : age(p) + (age(p) === 1 ? ' day ago' : ' days ago'))
const ageCls = (p: any) => (age(p) > 7 ? 'bad' : age(p) > 3 ? 'warn' : '')
const total = computed(() => queue.value.reduce((a, p) => a + Number(p.amount), 0))
const oldest = computed(() => queue.value.reduce((a, p) => Math.max(a, age(p)), 0))
const in30 = computed(() => done.value.filter((p) => days(String(p.cleared_on), today.value) <= 30))
const done30 = computed(() => in30.value.reduce((a, p) => a + Number(p.amount), 0)), done30n = computed(() => in30.value.length)

// search: text, or an amount typed from the bank statement (commas and the yen sign are ignored)
const digits = (s: string) => s.replace(/[^0-9]/g, '')
const hay = (p: any) => [p.party, p.no, p.invoice_no, p.bank_ref, p.car, p.receipt_no, ...(p.parts || []).map((w: any) => w.no)].filter(Boolean).join(' ').toLowerCase()
const matches = (p: any) => {
  const s = q.value.trim().toLowerCase()
  if (!s) return true
  if (hay(p).includes(s)) return true
  const d = digits(s)
  return d.length >= 3 && (digits(String(Math.round(Number(p.amount)))).includes(d) || (fm[p.id] ? digits(String(fm[p.id]!.amount)).includes(d) : false))
}
const shownQueue = computed(() => queue.value.filter(matches))
const shownDone = computed(() => done.value.filter(matches))
const shownDoneTotal = computed(() => shownDone.value.reduce((a, p) => a + Number(p.amount), 0))
const isHit = (p: any) => { const d = digits(q.value); return d.length >= 4 && digits(String(Math.round(Number(p.amount)))) === d }

const ready = (p: any) => !!fm[p.id]?.ref.trim() && !!fm[p.id]?.on && Number(fm[p.id]?.amount) > 0
const diff = (p: any) => Number(fm[p.id]?.amount || 0) - Number(p.amount)
const diffText = (p: any) => (!(Number(fm[p.id]?.amount) > 0) ? '' : diff(p) === 0 ? '✓ Matches' : diff(p) < 0 ? `Short ${yen(-diff(p))}` : `Over ${yen(diff(p))}`)
const diffCls = (p: any) => (!(Number(fm[p.id]?.amount) > 0) ? '' : diff(p) === 0 ? 'good' : 'warnc')

const chosen = computed(() => queue.value.filter((p) => picked.value[p.id]))
const chosenTotal = computed(() => chosen.value.reduce((a, p) => a + Number(fm[p.id]?.amount || 0), 0))
const allPicked = computed(() => shownQueue.value.length > 0 && shownQueue.value.every((p) => picked.value[p.id]))
const pickAll = (on: boolean) => { const m = { ...picked.value }; for (const p of shownQueue.value) m[p.id] = on; picked.value = m }

async function load() {
  const bl = await db.rpc('bank_accounts_list')
  banks.value = ((bl.data as any[]) || []).filter((b) => b.active)
  if (!acct.value) acct.value = banks.value.find((b) => b.id === route.query.a)?.id || banks.value.find((b) => b.is_default)?.id || banks.value[0]?.id || ''
  const { data, error } = await db.rpc('clearing_list')
  loading.value = false
  if (error) { err.value = error.message; return }
  const x = data as any
  today.value = x.today; allQueue.value = x.queue || []; allDone.value = x.done || []
  if (acct.value) { const r = await db.rpc('bank_recon_data', { p_account: acct.value }); recon.value = r.error ? null : r.data }
  for (const p of allQueue.value) if (!fm[p.id]) fm[p.id] = { on: x.today, amount: Number(p.amount), ref: p.bank_ref || '' }
  picked.value = Object.fromEntries(Object.entries(picked.value).filter(([k, v]) => v && queue.value.some((p) => p.id === k)))
}
async function pickAcct(id: string) { acct.value = id; router.replace({ query: { a: id } }); picked.value = {}; const r = await db.rpc('bank_recon_data', { p_account: id }); recon.value = r.error ? null : r.data; if (tab.value === 'stmts' && !recon.value) tab.value = 'todo' }
async function call(p: any) {
  const f = fm[p.id]!
  const { data, error } = await db.rpc('settlement_clear', { p_payment: p.id, p_cleared_on: f.on, p_amount: Number(f.amount), p_bank_ref: f.ref })
  if (error) throw new Error(`${p.party} ${p.no}: ${error.message}`)
  return String(data)
}
async function reconcileOne(p: any) {
  err.value = ''; msg.value = ''
  if (diff(p) !== 0 && !await askYes(`${p.party}: the dealer sent ${yen(p.amount)} but the statement shows ${yen(fm[p.id]!.amount)} (${diff(p) < 0 ? 'short ' + yen(-diff(p)) + ', the rest stays outstanding on the invoice' : 'over ' + yen(diff(p))}). Reconcile with the statement amount?`, { title: 'Amount differs', ok: 'Reconcile' })) return
  busy.value = p.id
  try { const rn = await call(p); msg.value = `Reconciled ${p.party} ${p.no}. Receipt ${rn}. The dealer is told.`; await load() } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
async function reconcileMany() {
  const list = chosen.value, bad = list.filter((p) => !ready(p))
  if (bad.length) { err.value = `Fill the date, amount and bank reference on every selected line first (${bad.map((p) => p.party + ' ' + p.no).join(', ')}).`; return }
  const odd = list.filter((p) => diff(p) !== 0)
  if (!await askYes(`Reconcile ${list.length} transfer${list.length === 1 ? '' : 's'} totalling ${yen(chosenTotal.value)}?${odd.length ? ' ' + odd.length + ' of them differ from what the dealer sent.' : ''}`, { title: 'Reconcile selected', ok: 'Reconcile' })) return
  err.value = ''; msg.value = ''; busy.value = 'many'
  let ok = 0; const fails: string[] = []
  for (const p of list) { try { await call(p); ok++ } catch (e: any) { fails.push(e.message) } }
  busy.value = ''; picked.value = {}
  msg.value = `${ok} reconciled.`; if (fails.length) err.value = fails.join(' · ')
  await load()
}
function exportCsv() {
  const esc = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`
  const rows = [['Statement date', 'Dealer', 'Invoice', 'For', 'Dealer sent', 'Bank reference', 'Receipt', 'Amount (JPY)'], ...shownDone.value.map((p) => [String(p.cleared_on).slice(0, 10), p.party, p.no, omWhat[p.kind] || p.kind, String(p.transfer_on).slice(0, 10), p.bank_ref, p.receipt_no, Math.round(Number(p.amount))])]
  const url = URL.createObjectURL(new Blob(['﻿' + rows.map((r) => r.map(esc).join(',')).join('\r\n')], { type: 'text/csv;charset=utf-8' }))
  const a = document.createElement('a'); a.href = url; a.download = `bank-reconciliation-${today.value}.csv`; a.click(); setTimeout(() => URL.revokeObjectURL(url), 5000)
}
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
onMounted(load)
</script>

<style scoped>
.accts { display: flex; gap: 8px; overflow-x: auto; padding-bottom: 4px; margin-bottom: 12px; }
.accts button { flex: 0 0 auto; display: flex; flex-direction: column; align-items: flex-start; gap: 1px; background: var(--s1); border: 1px solid var(--line); color: var(--tx); border-radius: 12px; padding: 9px 14px; cursor: pointer; font: inherit; text-align: left; min-height: 44px; }
.accts button.on { border-color: var(--ac); box-shadow: inset 0 0 0 1px var(--ac); }
.goes { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 12px; }
.stlist { display: grid; gap: 10px; } .st { display: flex; flex-direction: column; gap: 8px; } .sttop { display: flex; flex-direction: column; gap: 2px; }
.stnums { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 10px; } .stnums > span { display: flex; flex-direction: column; } .stnums b { font-variant-numeric: tabular-nums; }
.tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; margin-bottom: 14px; }
.tile { display: flex; flex-direction: column; gap: 2px; } .tile b { font-size: 22px; } .tile.warnt b { color: var(--warn); }
.bar { display: flex; gap: 12px; align-items: center; justify-content: space-between; flex-wrap: wrap; margin-bottom: 12px; }
.tabs { display: flex; gap: 4px; border-bottom: 1px solid var(--line); }
.tabs button { background: none; border: 0; color: var(--mu); padding: 9px 14px; cursor: pointer; font: inherit; border-bottom: 2px solid transparent; margin-bottom: -1px; }
.tabs button.on { color: var(--tx); border-bottom-color: var(--ac); font-weight: 600; }
.n { background: var(--line); border-radius: 10px; padding: 1px 8px; font-size: 12px; margin-left: 4px; }
.search { flex: 1 1 320px; max-width: 520px; }
.bulk { display: flex; gap: 12px; align-items: center; flex-wrap: wrap; margin-bottom: 10px; border-color: var(--ac); }
.bulk .muted { flex: 1 1 200px; }
.row.between { display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; }
.tbl { padding: 0; overflow-x: auto; }
.th, .tr { display: grid; grid-template-columns: 30px minmax(150px, 1.4fr) 104px 100px 132px 140px 128px 92px 96px; gap: 8px; align-items: center; padding: 10px 14px; }
.done .th, .done .tr { grid-template-columns: 112px minmax(170px, 1.6fr) 104px 140px 96px 110px 100px; }
.th { font-size: 12px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; border-bottom: 1px solid var(--line); background: rgba(255, 255, 255, .02); }
.tr { border-top: 1px solid var(--line); } .th + .tr { border-top: 0; }
.tr:hover { background: rgba(255, 255, 255, .02); }
.tr.sel { background: rgba(255, 107, 53, .07); } .tr.hit { box-shadow: inset 3px 0 0 var(--ac); background: rgba(255, 107, 53, .1); }
.r { text-align: right; } .exp b { font-variant-numeric: tabular-nums; }
.who { display: flex; flex-direction: column; gap: 2px; min-width: 0; } .who b { overflow-wrap: anywhere; } .comb { line-height: 1.35; }
.sent { display: flex; flex-direction: column; gap: 1px; } .age { font-size: 12px; color: var(--mu); } .age.warn { color: var(--warn); } .age.bad { color: var(--bad); }
.res { font-size: 13px; font-weight: 600; } .res.good { color: var(--ok); } .res.warnc { color: var(--warn); }
.act { display: flex; gap: 10px; align-items: center; justify-content: flex-end; }
.ck { display: grid; place-items: center; } .ck input { width: 16px; height: 16px; }
.tr input:not([type=checkbox]) { width: 100%; min-width: 0; }
.linkbtn { background: none; border: 0; color: var(--ac); cursor: pointer; padding: 0; font: inherit; text-decoration: underline; text-align: left; }
@media (max-width: 1420px) {
  .todo { overflow: visible; }
  .todo .th { display: none; }
  /* a card per transfer: two equal columns, the dealer and the button across both, the tick box in the corner */
  .todo .tr { position: relative; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; padding: 16px; align-items: start; }
  .todo .tr .ck { position: absolute; top: 14px; right: 14px; }
  .todo .tr .who { grid-column: 1 / -1; padding-right: 36px; }
  .todo .tr > div[data-l]:not(.who)::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; margin-bottom: 3px; }
  .todo .tr .r { text-align: left; }
  .todo .tr .res { align-self: end; padding-bottom: 10px; }
  .todo .tr .act { grid-column: 1 / -1; justify-content: stretch; } .todo .tr .act .btn { width: 100%; }
}
@media (max-width: 1000px) {
  .done .th { display: none; }
  .done .tr { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; padding: 16px; align-items: start; }
  .done .tr .who { grid-column: 1 / -1; } .done .tr .act { grid-column: 1 / -1; justify-content: flex-start; }
  .done .tr > div[data-l]:not(.who)::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; margin-bottom: 3px; }
  .done .tr .r { text-align: left; }
}
@media (max-width: 600px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; } .tile:first-child { grid-column: 1 / -1; } .tile { padding: 12px 14px; } .tile b { font-size: 19px; } .tabs button { padding: 9px 10px; } }
@media (max-width: 480px) { .tr { grid-template-columns: minmax(0, 1fr); } .done .tr { grid-template-columns: minmax(0, 1fr); } }
</style>
