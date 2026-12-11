<template>
  <div class="om stmtup">
    <NuxtLink to="/reconciliation" class="back">← Bank reconciliation</NuxtLink>
    <h1>Upload a bank statement</h1>
    <p class="sub">Choose the statement your bank gives you (CSV or PDF). It is read here in your browser, checked line by line, and only saved when you press Save. Lines already on file are skipped, so overlapping months are safe.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="done" class="card okcard" role="status">
      <b>Saved. {{ done.added }} new line{{ done.added === 1 ? '' : 's' }}<template v-if="done.skipped">, {{ done.skipped }} already on file</template>.</b>
      <div class="goes"><NuxtLink :to="'/reconciliation/match?a=' + acct" class="btn omb">Match side by side</NuxtLink><NuxtLink :to="'/reconciliation?a=' + acct" class="btn ghost omb">Back to reconciliation</NuxtLink></div>
    </div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="!done">
      <p v-if="!banks.length" class="card muted">There is no bank account yet. An admin adds one in Company profile, Bank.</p>
      <template v-else>
        <div class="card step">
          <label class="f">Which bank account is this statement for?
            <select v-model="acct" @change="reread"><option v-for="b in banks" :key="b.id" :value="b.id">{{ b.nickname }} · {{ b.account_no }} ({{ b.currency }})</option></select>
          </label>
          <label class="f">Statement file (CSV or PDF)
            <FileDrop v-model="file" accept=".csv,.pdf,application/pdf,text/csv" clearable @update:model-value="read" />
          </label>
          <p v-if="reading" class="muted small"><span class="spin" aria-hidden="true"></span>Reading the statement ...</p>
        </div>

        <template v-if="st">
          <div class="checks card">
            <div class="chk" :class="st.chainOk ? 'good' : 'bad'"><span class="mk">{{ st.chainOk ? '✓' : '✗' }}</span><span>{{ st.chainOk ? 'The balance adds up on every line, so nothing is missing or misread.' : 'The balance stops adding up at line ' + st.chainBreak + '. A line may be missing, so this file cannot be saved.' }}</span></div>
            <div class="chk" :class="acctState.cls"><span class="mk">{{ acctState.mark }}</span><span>{{ acctState.text }}</span></div>
            <div class="chk" :class="st.lines.some((l) => l.date > today) ? 'bad' : 'good'"><span class="mk">{{ st.lines.some((l) => l.date > today) ? '✗' : '✓' }}</span><span>{{ omDay(st.from) }} to {{ omDay(st.to) }}, {{ st.lines.length }} line{{ st.lines.length === 1 ? '' : 's' }}<template v-if="fees"> · {{ fees }} foreign-transfer fee{{ fees === 1 ? '' : 's' }} found (kept with their transfer)</template></span></div>
          </div>

          <div class="nums">
            <div class="card"><span class="muted small">Opening balance</span><b>{{ yen(st.opening) }}</b></div>
            <div class="card"><span class="muted small">Money in</span><b class="inn">{{ yen(st.totalIn) }}</b><span class="muted small">{{ nIn }} line{{ nIn === 1 ? '' : 's' }}</span></div>
            <div class="card"><span class="muted small">Money out</span><b class="outt">{{ yen(st.totalOut) }}</b><span class="muted small">{{ nOut }} line{{ nOut === 1 ? '' : 's' }}</span></div>
            <div class="card"><span class="muted small">Closing balance</span><b>{{ yen(st.closing) }}</b></div>
          </div>

          <div class="savebar">
            <span v-if="file?.type === 'application/pdf' || /\.pdf$/i.test(file?.name || '')" class="muted small">The PDF is kept with the statement.</span>
            <span v-else class="muted small">The lines are saved. A CSV file itself is not kept.</span>
            <button class="btn omb" :disabled="!canSave || busy" @click="save">{{ busy ? 'Saving ...' : 'Save ' + st.lines.length + ' lines' }}</button>
          </div>

          <div class="card lines">
            <div class="lhead"><b>What will be saved</b><div class="chips"><button v-for="c in CH" :key="c.k" type="button" :class="{ on: show === c.k }" @click="show = c.k">{{ c.t }}</button></div></div>
            <div class="th"><span>Date</span><span>Description</span><span class="r">Out</span><span class="r">In</span><span class="r">Balance</span></div>
            <div class="body">
              <div v-for="(l, i) in shown" :key="i" class="tr" :class="{ fee: /手数料/.test(l.desc) }">
                <span class="sdate">{{ omDay(l.date) }}</span>
                <span class="sdesc">{{ l.desc }}</span>
                <span class="am r out" :class="{ z: !l.out }"><i class="lbl">Out</i>{{ l.out ? yen(l.out) : '—' }}</span>
                <span class="am r in" :class="{ z: !l.in }"><i class="lbl">In</i>{{ l.in ? yen(l.in) : '—' }}</span>
                <span class="am r bal"><i class="lbl">Balance</i>{{ yen(l.bal) }}</span>
              </div>
            </div>
          </div>

        </template>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay, omUpload } from '../../../../../packages/base/app/utils/orderMoney'
import { readStatementFile, type Stmt } from '../../utils/bankStatement'
const db = useDb(), route = useRoute()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), reading = ref(false), busy = ref(false), err = ref(''), today = ref('9999-12-31')
const banks = ref<any[]>([]), acct = ref(''), file = ref<File | null>(null), st = ref<Stmt | null>(null), done = ref<any>(null)
const show = ref<'all' | 'in' | 'out'>('all')
const CH = [{ k: 'all', t: 'All' }, { k: 'in', t: 'Money in' }, { k: 'out', t: 'Money out' }] as const

const bank = computed(() => banks.value.find((b) => b.id === acct.value))
const dg = (s: unknown) => String(s ?? '').replace(/\D/g, '')
const acctState = computed(() => {
  if (!st.value || !bank.value) return { cls: '', mark: '', text: '' }
  if (!st.value.accountNo) return { cls: 'warn', mark: '!', text: 'This file does not say which account it is for (a CSV never does). Check you chose the right one above: ' + bank.value.nickname + '.' }
  if (dg(st.value.accountNo) === dg(bank.value.account_no)) return { cls: 'good', mark: '✓', text: 'Account ' + st.value.accountNo + ' on the statement matches ' + bank.value.nickname + '.' }
  return { cls: 'bad', mark: '✗', text: 'The statement is for account ' + st.value.accountNo + ' but you chose ' + bank.value.nickname + ' (' + bank.value.account_no + '). Choose the right account above.' }
})
const nIn = computed(() => st.value?.lines.filter((l) => l.in > 0).length || 0)
const nOut = computed(() => st.value?.lines.filter((l) => l.out > 0).length || 0)
const fees = computed(() => st.value?.lines.filter((l) => /外貨送金手数料/.test(l.desc)).length || 0)
const shown = computed(() => (st.value ? [...st.value.lines].reverse().filter((l) => show.value === 'all' || (show.value === 'in' ? l.in > 0 : l.out > 0)) : []))
const canSave = computed(() => !!st.value && st.value.chainOk && acctState.value.cls !== 'bad' && !st.value.lines.some((l) => l.date > today.value))

async function read() {
  st.value = null; err.value = ''; done.value = null
  if (!file.value) return
  reading.value = true
  try { st.value = await readStatementFile(file.value) } catch (e: any) { err.value = 'This file could not be read as a bank statement: ' + (e?.message || e) }
  reading.value = false
}
const reread = () => { /* the account only changes the check, not the file */ }
async function save() {
  if (!st.value || !file.value) return
  busy.value = true; err.value = ''
  try {
    let path: string | null = null
    if (file.value.type === 'application/pdf') path = await omUpload(db, 'bank', acct.value, file.value)
    const p = { file_name: file.value.name, file_path: path, period_from: st.value.from, period_to: st.value.to, lines: st.value.lines.map((l) => ({ date: l.date, desc: l.desc, out: l.out, in: l.in, bal: l.bal })) }
    const { data, error } = await db.rpc('bank_statement_import', { p_account: acct.value, p })
    if (error) throw error
    done.value = data
  } catch (e: any) { err.value = e.message || String(e) } finally { busy.value = false }
}
onMounted(async () => {
  const [b, c] = await Promise.all([db.rpc('bank_accounts_list'), db.rpc('clearing_list')])
  if (b.error) err.value = b.error.message
  banks.value = ((b.data as any[]) || []).filter((x) => x.active)
  acct.value = banks.value.find((x) => x.id === route.query.a)?.id || banks.value.find((x) => x.is_default)?.id || banks.value[0]?.id || ''
  today.value = (c.data as any)?.today || '9999-12-31'
  loading.value = false
})
</script>

<style scoped>
.back { display: inline-block; margin-bottom: 8px; color: var(--ac); text-decoration: none; }
.step { display: grid; gap: 12px; margin-bottom: 12px; } .step .f { margin-top: 0; }
.okcard { border-color: var(--ok); display: flex; flex-direction: column; gap: 10px; margin-bottom: 12px; }
.goes { display: flex; gap: 8px; flex-wrap: wrap; }
.checks { display: flex; flex-direction: column; gap: 8px; margin-bottom: 12px; }
.chk { display: flex; gap: 10px; align-items: flex-start; line-height: 1.4; } .chk .mk { flex: 0 0 22px; height: 22px; border-radius: 50%; display: grid; place-items: center; font-size: 13px; font-weight: 700; border: 1px solid var(--line); }
.chk.good .mk { color: var(--ok); border-color: var(--ok); } .chk.bad { color: var(--bad); } .chk.bad .mk { border-color: var(--bad); } .chk.warn .mk { color: var(--warn); border-color: var(--warn); }
.nums { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; margin-bottom: 12px; }
.nums .card { display: flex; flex-direction: column; gap: 2px; min-width: 0; } .nums b { font-size: 1.15rem; font-variant-numeric: tabular-nums; overflow-wrap: anywhere; }
.inn { color: var(--ok); } .outt { color: var(--bad); }
.lines { padding: 0; overflow: hidden; margin-bottom: 20px; }
.lhead { display: flex; gap: 10px; align-items: center; justify-content: space-between; flex-wrap: wrap; padding: 12px 14px; border-bottom: 1px solid var(--line); }
.chips { display: flex; gap: 6px; } .chips button { background: none; border: 1px solid var(--line); color: var(--mu); border-radius: 999px; padding: 6px 12px; font: inherit; cursor: pointer; min-height: 36px; } .chips button.on { border-color: var(--ac); color: var(--tx); }
.th, .tr { display: grid; grid-template-columns: 108px minmax(0, 1fr) 118px 118px 130px; gap: 10px; align-items: center; padding: 8px 14px; }
.th { font-size: 12px; color: var(--mu); text-transform: uppercase; letter-spacing: .03em; border-bottom: 1px solid var(--line); }
.body { max-height: 56vh; overflow: auto; }
.tr { border-top: 1px solid var(--line); } .body .tr:first-child { border-top: 0; }
.tr.fee .sdesc { color: var(--mu); }
.r { text-align: right; font-variant-numeric: tabular-nums; } .am.z { color: var(--mu); } .am.in:not(.z) { color: var(--ok); } .am.out:not(.z) { color: var(--bad); }
.sdesc { overflow-wrap: anywhere; } .lbl { display: none; }
.savebar { display: flex; gap: 12px; align-items: center; justify-content: space-between; flex-wrap: wrap; margin: 0 0 12px; }
@media (max-width: 760px) {
  .nums { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .th { display: none; }
  .body { max-height: none; overflow: visible; }
  /* a card per line: date and amount on top, the description under it, then the money in/out and the balance */
  .tr { grid-template-columns: minmax(0, 1fr) auto; gap: 4px 12px; padding: 12px 14px; }
  .tr .sdate { grid-column: 1; font-size: 12px; color: var(--mu); }
  .tr .sdesc { grid-column: 1 / -1; grid-row: 2; font-weight: 600; }
  .tr .am { grid-column: auto; text-align: right; }
  .tr .am.z { display: none; }
  .tr .am.out, .tr .am.in { grid-column: 2; grid-row: 1; font-weight: 700; }
  .tr .am.bal { grid-column: 1 / -1; grid-row: 3; text-align: left; font-size: 12px; color: var(--mu); }
  .tr .am.bal .lbl { display: inline; font-style: normal; margin-right: 6px; }
  .tr .am.out .lbl, .tr .am.in .lbl { display: inline; font-style: normal; font-size: 11px; font-weight: 400; color: var(--mu); margin-right: 6px; }
  .savebar .btn { flex: 1 1 100%; }
}
@media (max-width: 400px) { .nums b { font-size: 1rem; } }
</style>
