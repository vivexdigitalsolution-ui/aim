<template>
  <div class="om rec">
    <h1>Bank reconciliation</h1>
    <p class="sub">Upload the bank statement and match it side by side with what the dealers sent. Only reconciled money counts as received.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div v-if="banks.length" class="accts" role="tablist" aria-label="Bank account">
        <button v-for="b in banks" :key="b.id" type="button" role="tab" :aria-selected="b.id === acct" :class="{ on: b.id === acct }" @click="pickAcct(b.id)"><b>{{ b.nickname }}</b><span v-if="b.bank_name" class="muted small">{{ b.bank_name }}</span><span class="muted small">{{ b.account_no }}<template v-if="b.waiting_n"> · {{ b.waiting_n }} waiting</template></span></button>
      </div>

      <div class="tiles">
        <div class="card tile"><span class="muted small">Waiting for the bank</span><b>{{ yen(total) }}</b><span class="muted small">{{ queue.length }} transfer{{ queue.length === 1 ? '' : 's' }}</span></div>
        <div class="card tile" :class="{ warnt: oldest > 7 }"><span class="muted small">Oldest waiting</span><b>{{ queue.length ? oldest + (oldest === 1 ? ' day' : ' days') : '—' }}</b><span class="muted small">since the dealer sent it</span></div>
        <div v-if="recon" class="card tile" :class="{ warnt: recon.lines_open > 0 }"><span class="muted small">Bank lines not matched</span><b>{{ yen(recon.lines_open_total) }}</b><span class="muted small">{{ recon.lines_open }} line{{ recon.lines_open === 1 ? '' : 's' }} of money in · statement {{ recon.covers_to ? 'to ' + omDay(recon.covers_to) : 'not uploaded yet' }}</span></div>
        <div class="card tile"><span class="muted small">Reconciled, last 30 days</span><b>{{ yen(done30) }}</b><span class="muted small">{{ done30n }} line{{ done30n === 1 ? '' : 's' }}</span></div>
      </div>

      <p v-if="backs.length" class="card backs">{{ backs.length }} refund receipt{{ backs.length === 1 ? '' : 's' }} ({{ yen(backs.reduce((a: number, x: any) => a + Number(x.amount), 0)) }}) waiting for the bank. <NuxtLink :to="'/reconciliation/match?a=' + acct" class="ac">Match side by side</NuxtLink></p>

      <div v-if="acct" class="goes">
        <NuxtLink :to="'/reconciliation/match?a=' + acct" class="btn omb">Match side by side</NuxtLink>
        <NuxtLink :to="'/reconciliation/upload?a=' + acct" class="btn ghost omb">Upload a statement</NuxtLink>
      </div>

      <div class="bar">
        <div class="tabs" role="tablist"><button role="tab" :aria-selected="tab === 'todo'" :class="{ on: tab === 'todo' }" @click="tab = 'todo'">Waiting for the bank <span class="n">{{ queue.length }}</span></button><button role="tab" :aria-selected="tab === 'done'" :class="{ on: tab === 'done' }" @click="tab = 'done'">Reconciled <span class="n">{{ done.length }}</span></button><button v-if="recon" role="tab" :aria-selected="tab === 'stmts'" :class="{ on: tab === 'stmts' }" @click="tab = 'stmts'">Statements <span class="n">{{ recon.statements.length }}</span></button></div>
        <input v-if="tab !== 'stmts'" v-model="q" class="search" type="search" placeholder="Search dealer, invoice, reference or amount" aria-label="Search" />
      </div>

      <!-- ── WAITING FOR THE BANK (read only: money is reconciled from a statement) ── -->
      <template v-if="tab === 'todo'">
        <p class="muted small wnote">Dealers told us they sent these. They are reconciled from the bank statement: upload it, then <NuxtLink :to="'/reconciliation/match?a=' + acct" class="ac">match side by side</NuxtLink>. The date the money reached the bank becomes the cleared date.</p>
        <p v-if="!queue.length" class="card muted">Nothing is waiting for the bank.</p>
        <p v-else-if="!shownQueue.length" class="card muted">No transfer matches “{{ q }}”.</p>
        <div v-if="shownQueue.length" class="tbl card wl">
          <div class="th"><span>Dealer and invoice</span><span>Dealer sent</span><span class="r">Paid in</span><span class="r">Amount</span></div>
          <div v-for="p in shownQueue" :key="p.id" class="tr go" role="link" tabindex="0" @click="open(p)" @keydown.enter="open(p)">
            <div class="who" data-l="Dealer">
              <b>{{ p.party }}</b>
              <span class="muted small">{{ p.no }}<template v-if="p.invoice_no"> · invoice {{ p.invoice_no }}</template> · {{ omWhat[p.kind] }}</span>
              <span v-if="(p.parts || []).length > 1" class="muted small comb">One transfer paying {{ p.parts.length }} invoices: <template v-for="(w, i) in p.parts" :key="w.order_id + w.kind">{{ w.no }} {{ omWhat[w.kind] }} {{ yen(w.amount) }}<template v-if="i < p.parts.length - 1">, </template></template></span>
            </div>
            <div class="sent" data-l="Dealer sent"><span>{{ omDay(p.transfer_on) }}</span><span class="age" :class="ageCls(p)">{{ ageText(p) }}</span></div>
            <div class="r" data-l="Paid in"><span v-if="p.sent_amount">{{ omForeign(p.sent_currency, p.sent_amount) }}</span><span v-else class="muted">—</span></div>
            <div class="r" data-l="Amount"><b>{{ yen(p.amount) }}</b></div>
            <div v-if="p.slip_path" class="act"><button type="button" class="linkbtn" @click.stop="view(p.slip_path)">Slip</button></div>
          </div>
        </div>
      </template>

      <!-- ── STATEMENTS ── -->
      <template v-else-if="tab === 'stmts'">
        <p v-if="!recon.statements.length" class="card muted">No statement uploaded for this account yet. Use <b>Upload a statement</b>.</p>
        <div v-else class="stlist">
          <NuxtLink v-for="s in recon.statements" :key="s.id" :to="'/reconciliation/statement?id=' + s.id" class="card st">
            <div class="sttop"><b>{{ omDay(s.period_from) }} to {{ omDay(s.period_to) }}</b><span class="muted small">{{ s.file_name || 'statement' }} · uploaded {{ omDay(s.at) }}<template v-if="s.by"> by {{ s.by }}</template></span></div>
            <div class="stnums"><span><span class="muted small">Opening</span><b>{{ yen(s.opening) }}</b></span><span><span class="muted small">Money in</span><b>{{ yen(s.in_total) }}</b></span><span><span class="muted small">Money out</span><b>{{ yen(s.out_total) }}</b></span><span><span class="muted small">Closing</span><b>{{ yen(s.closing) }}</b></span><span><span class="muted small">Lines</span><b>{{ s.new_count }} new of {{ s.line_count }}</b></span></div>
            <span class="ac small">Open the statement →</span>
          </NuxtLink>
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
          <div v-for="p in shownDone" :key="p.id" class="tr go" role="link" tabindex="0" @click="open(p)" @keydown.enter="open(p)">
            <div data-l="Statement date">{{ omDay(p.cleared_on) }}</div>
            <div class="who" data-l="Dealer"><b>{{ p.party }}</b><span class="muted small">{{ p.no }} · {{ omWhat[p.kind] }}<template v-if="p.by"> · by {{ p.by }}</template></span></div>
            <div data-l="Dealer sent">{{ omDay(p.transfer_on) }}</div>
            <div data-l="Bank reference">{{ p.bank_ref || '—' }}</div>
            <div data-l="Receipt">{{ p.receipt_no || '—' }}</div>
            <div data-l="Amount" class="r"><b>{{ yen(p.amount) }}</b></div>
            <div v-if="p.slip_path" class="act"><button type="button" class="linkbtn" @click.stop="view(p.slip_path)">Slip</button></div>
          </div>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omWhat, omOpenFile, omForeign } from '../../../../../packages/base/app/utils/orderMoney'
const db = useDb()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const allQueue = ref<any[]>([]), allDone = ref<any[]>([]), banks = ref<any[]>([]), acct = ref(''), recon = ref<any>(null)
const route = useRoute(), router = useRouter()
// refunds recorded with a receipt, not yet matched
const refunds = ref<any[]>([])
const backs = computed(() => refunds.value.filter((x) => x.status === 'recorded' && x.bank_account_id === acct.value))
const queue = computed(() => (acct.value ? allQueue.value.filter((p) => p.bank_account_id === acct.value) : allQueue.value))
const done = computed(() => (acct.value ? allDone.value.filter((p) => p.bank_account_id === acct.value) : allDone.value))
const today = ref(''), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(''), tab = ref<'todo' | 'done' | 'stmts'>('todo'), q = ref('')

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
  return d.length >= 3 && (digits(String(Math.round(Number(p.amount)))).includes(d) || false)
}
const shownQueue = computed(() => queue.value.filter(matches))
const shownDone = computed(() => done.value.filter(matches))
const shownDoneTotal = computed(() => shownDone.value.reduce((a, p) => a + Number(p.amount), 0))

async function load() {
  const bl = await db.rpc('bank_accounts_list')
  banks.value = ((bl.data as any[]) || []).filter((b) => b.active)
  if (!acct.value) acct.value = banks.value.find((b) => b.id === route.query.a)?.id || banks.value.find((b) => b.is_default)?.id || banks.value[0]?.id || ''
  const { data, error } = await db.rpc('clearing_list')
  loading.value = false
  if (error) { err.value = error.message; return }
  const x = data as any
  today.value = x.today
  db.rpc('refund_receipts_list').then((r: any) => { refunds.value = r.error ? [] : r.data || [] })
  allQueue.value = x.queue || []; allDone.value = x.done || []
  if (acct.value) { const r = await db.rpc('bank_recon_data', { p_account: acct.value }); recon.value = r.error ? null : r.data }
}
async function pickAcct(id: string) { acct.value = id; router.replace({ query: { a: id } }); const r = await db.rpc('bank_recon_data', { p_account: id }); recon.value = r.error ? null : r.data; if (tab.value === 'stmts' && !recon.value) tab.value = 'todo' }
function exportCsv() {
  const esc = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`
  const rows = [['Statement date', 'Dealer', 'Invoice', 'For', 'Dealer sent', 'Bank reference', 'Receipt', 'Amount (JPY)'], ...shownDone.value.map((p) => [String(p.cleared_on).slice(0, 10), p.party, p.no, omWhat[p.kind] || p.kind, String(p.transfer_on).slice(0, 10), p.bank_ref, p.receipt_no, Math.round(Number(p.amount))])]
  const url = URL.createObjectURL(new Blob(['﻿' + rows.map((r) => r.map(esc).join(',')).join('\r\n')], { type: 'text/csv;charset=utf-8' }))
  const a = document.createElement('a'); a.href = url; a.download = `bank-reconciliation-${today.value}.csv`; a.click(); setTimeout(() => URL.revokeObjectURL(url), 5000)
}
const open = (p: any) => router.push('/settlement/' + p.order_id)
async function view(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
onMounted(load)
</script>

<style scoped>
.accts { display: flex; gap: 8px; overflow-x: auto; overflow-y: hidden; padding-bottom: 4px; margin-bottom: 12px; }
.accts button { flex: 0 0 auto; display: flex; flex-direction: column; align-items: flex-start; gap: 1px; background: var(--s1); border: 1px solid var(--line); color: var(--tx); border-radius: 12px; padding: 9px 14px; cursor: pointer; font: inherit; text-align: left; min-height: 44px; }
.accts button.on { border-color: var(--ac); box-shadow: inset 0 0 0 1px var(--ac); }
.backs { margin-bottom: 12px; border-color: var(--warn); }
.goes { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 12px; }
.stlist { display: grid; gap: 10px; } .st { text-decoration: none; color: inherit; cursor: pointer; } .st:hover { border-color: var(--mu); } .st { display: flex; flex-direction: column; gap: 8px; } .sttop { display: flex; flex-direction: column; gap: 2px; }
.stnums { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 10px; } .stnums > span { display: flex; flex-direction: column; } .stnums b { font-variant-numeric: tabular-nums; }
.wnote { margin: 4px 0 14px; line-height: 1.5; }
.wl .th, .wl .tr { grid-template-columns: minmax(180px, 1.6fr) 130px 150px 130px 60px; }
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
.tr.go { cursor: pointer; } .tr.go:hover { background: rgba(255, 255, 255, .045); } .tr.go:focus-visible { outline: 2px solid var(--ac); outline-offset: -2px; }
.tr.sel { background: rgba(255, 107, 53, .07); } .tr.hit { box-shadow: inset 3px 0 0 var(--ac); background: rgba(255, 107, 53, .1); }
.r { text-align: right; } .exp b { font-variant-numeric: tabular-nums; }
.who { display: flex; flex-direction: column; gap: 2px; min-width: 0; } .who b { overflow-wrap: anywhere; } .comb { line-height: 1.35; }
.sent { display: flex; flex-direction: column; gap: 1px; } .age { font-size: 12px; color: var(--mu); } .age.warn { color: var(--warn); } .age.bad { color: var(--bad); }
.res { font-size: 13px; font-weight: 600; } .res.good { color: var(--ok); } .res.warnc { color: var(--warn); }
.act { display: flex; gap: 10px; align-items: center; justify-content: flex-end; }
.ck { display: grid; place-items: center; } .ck input { width: 16px; height: 16px; }
.tr input:not([type=checkbox]) { width: 100%; min-width: 0; }
.linkbtn { background: none; border: 0; color: var(--ac); cursor: pointer; padding: 0; font: inherit; text-decoration: underline; text-align: left; }
@media (max-width: 1000px) {
  .wl { overflow: visible; } .wl .th { display: none; }
  .wl .tr { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; padding: 16px; align-items: start; }
  .wl .tr .who { grid-column: 1 / -1; } .wl .tr .act { grid-column: 1 / -1; justify-content: flex-start; }
  .wl .tr > div[data-l]:not(.who)::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; margin-bottom: 3px; }
  .wl .tr .r { text-align: left; }
  .done .th { display: none; }
  .done .tr { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; padding: 16px; align-items: start; }
  .done .tr .who { grid-column: 1 / -1; } .done .tr .act { grid-column: 1 / -1; justify-content: flex-start; }
  .done .tr > div[data-l]:not(.who)::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; margin-bottom: 3px; }
  .done .tr .r { text-align: left; }
}
@media (max-width: 760px) {
  .rec > .sub { display: none; }
  .accts { flex-direction: column; overflow: visible; padding-bottom: 0; margin-bottom: 10px; }
  .accts button { width: 100%; }
  .goes { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .goes .btn { width: 100%; text-align: center; justify-content: center; }
}
@media (max-width: 600px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; } .tile { padding: 12px 14px; min-width: 0; } .tile b { font-size: 18px; } .tabs button { padding: 9px 10px; } }
@media (max-width: 480px) { .tr { grid-template-columns: minmax(0, 1fr); } .done .tr { grid-template-columns: minmax(0, 1fr); } }
</style>
