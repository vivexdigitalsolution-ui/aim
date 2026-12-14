<template>
  <div class="card bankacc" aria-label="Bank accounts">
    <div class="head">
      <div>
        <h2>Bank accounts</h2>
        <p class="muted small">Dealers send money to these. The <b>default</b> account is printed on every new invoice and shown to dealers in My payments. An invoice already issued keeps the account it was issued with. When a dealer's transfer is recorded, staff choose which account it went to.</p>
      </div>
      <button v-if="isAdmin && !form" type="button" class="btn omb" @click="startAdd">Add an account</button>
    </div>
    <p v-if="err" class="err" role="alert">{{ err }}</p>
    <p v-if="msg" class="okmsg" role="status">{{ msg }}</p>
    <p v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</p>
    <p v-else-if="!rows.length && !form" class="muted">No bank account yet. {{ isAdmin ? 'Add the first one: it becomes the default.' : 'An admin adds them here.' }}</p>

    <div class="list">
      <article v-for="a in rows" :key="a.id" class="acc" :class="{ off: !a.active, def: a.is_default }">
        <div class="top">
          <b class="nick">{{ a.nickname }}</b>
          <span v-if="a.is_default" class="tag ok">Default</span>
          <span v-if="!a.active" class="tag">Not in use</span>
          <span class="tag cur">{{ a.currency }}</span>
        </div>
        <p class="det">{{ a.bank_name || 'Bank name not set' }}<template v-if="a.branch_code"> · branch {{ a.branch_code }}</template></p>
        <p class="no">{{ a.account_no }}</p>
        <p v-if="Number(a.fee_jpy) > 0" class="muted small">Bank charge {{ yen(a.fee_jpy) }} per transfer</p>
        <p v-if="a.beneficiary" class="muted small">{{ a.beneficiary }}<template v-if="a.swift"> · SWIFT {{ a.swift }}</template></p>
        <div class="stats">
          <span><b>{{ a.waiting_n }}</b> transfer{{ a.waiting_n === 1 ? '' : 's' }} waiting<template v-if="a.waiting_n"> ({{ yen(a.waiting_total) }})</template></span>
          <span><b>{{ a.open_lines }}</b> statement line{{ a.open_lines === 1 ? '' : 's' }} open</span>
          <span>Statement up to <b>{{ a.last_statement_to || 'none yet' }}</b></span>
        </div>
        <div v-if="isAdmin" class="acts">
          <button type="button" class="btn ghost omb" @click="startEdit(a)">Edit</button>
          <button v-if="!a.is_default && a.active" type="button" class="btn ghost omb" :disabled="busy" @click="makeDefault(a)">Make default</button>
          <button v-if="a.active && !a.is_default" type="button" class="btn ghost omb" :disabled="busy" @click="setActive(a, false)">Stop using</button>
          <button v-if="!a.active" type="button" class="btn ghost omb" :disabled="busy" @click="setActive(a, true)">Use again</button>
        </div>
      </article>
    </div>

    <div v-if="form" class="edit" @keydown.enter.prevent>
      <h3>{{ form.id ? 'Edit account' : 'New account' }}</h3>
      <p class="muted small">Type it from the bank's own record and check every digit.</p>
      <div class="omgrid">
        <label class="f">Nickname<input v-model="form.nickname" placeholder="e.g. Docomo SMTB main" /></label>
        <label class="f">Currency<select v-model="form.currency"><option v-for="c in currencies" :key="c.code" :value="c.code">{{ c.code }} · {{ c.name }}</option></select></label>
        <label class="f">Bank name<input v-model="form.bank_name" /></label>
        <label class="f">Account number<input v-model="form.account_no" inputmode="numeric" /></label>
        <label class="f">Branch code<input v-model="form.branch_code" /></label>
        <label class="f">SWIFT code<input v-model="form.swift" /></label>
        <label class="f">Bank charge per transfer (¥)<input v-model="form.fee_jpy" inputmode="numeric" placeholder="e.g. 100" /><span class="muted small">Filled in by itself when a payment is recorded from this account.</span></label>
        <label class="f omwide">Beneficiary<input v-model="form.beneficiary" /></label>
        <label class="f omwide">Bank address<textarea v-model="form.bank_address" rows="2" /></label>
        <label class="f omwide">Beneficiary address<textarea v-model="form.beneficiary_address" rows="2" /></label>
      </div>
      <div class="omrow">
        <button type="button" class="btn omb" :disabled="busy" @click="save">{{ busy ? 'Saving ...' : 'Save account' }}</button>
        <button type="button" class="btn ghost omb" :disabled="busy" @click="form = null">Cancel</button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { omMissing } from '../../../../packages/base/app/utils/orderMoney'
defineProps<{ isAdmin: boolean }>()
const db = useDb()
const rows = ref<any[]>([]), currencies = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), msg = ref('')
const form = ref<any>(null)
const yen = (n: number) => '¥' + Math.round(Number(n || 0)).toLocaleString('en-US')

async function load() {
  const [a, c] = await Promise.all([db.rpc('bank_accounts_list'), db.from('currencies').select('code,name').order('code')])
  if (a.error) { err.value = omMissing(a.error) ? 'To keep several bank accounts, run supabase/migrations/130_bank_accounts_statements.sql in the Supabase SQL Editor.' : a.error.message; loading.value = false; return }
  rows.value = (a.data as any[]) || []
  currencies.value = (c.data as any[])?.length ? (c.data as any[]) : [{ code: 'JPY', name: 'Japanese yen' }]
  loading.value = false
}
const blank = () => ({ id: null, nickname: '', bank_name: '', account_no: '', branch_code: '', swift: '', beneficiary: '', bank_address: '', beneficiary_address: '', currency: 'JPY', fee_jpy: '' })
function startAdd() { msg.value = ''; err.value = ''; form.value = blank() }
function startEdit(a: any) { msg.value = ''; err.value = ''; form.value = { ...blank(), ...Object.fromEntries(Object.entries(a).map(([k, v]) => [k, v ?? ''])) } }
async function run(fn: () => PromiseLike<{ error: any }>, done: string) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await fn()
  busy.value = false
  if (error) { err.value = error.message; return false }
  msg.value = done; await load(); return true
}
async function save() {
  const f = form.value
  const ok = await run(() => db.rpc('bank_account_save', { p: { id: f.id || null, nickname: f.nickname, bank_name: f.bank_name, account_no: f.account_no, branch_code: f.branch_code, swift: f.swift, beneficiary: f.beneficiary, bank_address: f.bank_address, beneficiary_address: f.beneficiary_address, currency: f.currency, fee_jpy: String(f.fee_jpy ?? '').replace(/[¥, ]/g, '') } }), 'Saved')
  if (ok) form.value = null
}
async function makeDefault(a: any) {
  if (!await askYes(`Make “${a.nickname}” the default? New invoices and the dealers' payment page will show this account. Invoices already issued keep theirs.`, { title: 'Default account', ok: 'Make default', cancel: 'Keep as it is' })) return
  await run(() => db.rpc('bank_account_default', { p_id: a.id }), '“' + a.nickname + '” is now the default')
}
async function setActive(a: any, on: boolean) {
  if (!on && !await askYes(`Stop using “${a.nickname}”? It can no longer be chosen for a new transfer. Its history stays.`, { title: 'Stop using', ok: 'Stop using', cancel: 'Keep it', danger: true })) return
  await run(() => db.rpc('bank_account_active', { p_id: a.id, p_active: on }), on ? 'Back in use' : 'Not in use any more')
}
onMounted(load)
</script>

<style scoped>
.head { display: flex; gap: 14px; align-items: flex-start; justify-content: space-between; flex-wrap: wrap; }
.head > div { flex: 1 1 320px; min-width: 0; }
.list { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 330px), 1fr)); gap: 12px; margin-top: 8px; }
.acc { border: 1px solid var(--line); border-radius: 12px; padding: 14px; background: var(--s1); min-width: 0; display: flex; flex-direction: column; gap: 4px; }
.acc.def { border-color: var(--ac, #f08a5d); }
.acc.off { opacity: .65; }
.top { display: flex; gap: 6px; align-items: center; flex-wrap: wrap; }
.nick { font-size: 1.05rem; overflow-wrap: anywhere; margin-right: auto; }
.tag { font-size: .72rem; padding: 2px 8px; border-radius: 999px; border: 1px solid var(--line); color: var(--mu); }
.tag.ok { border-color: var(--ok, #3cb371); color: var(--ok, #3cb371); }
.det, .no { margin: 0; overflow-wrap: anywhere; }
.no { font-size: 1.2rem; font-weight: 700; letter-spacing: .03em; }
.stats { display: flex; flex-direction: column; gap: 2px; font-size: .85rem; color: var(--mu); margin: 8px 0 4px; }
.acts { display: flex; gap: 8px; flex-wrap: wrap; margin-top: auto; padding-top: 8px; }
.edit { margin-top: 16px; padding-top: 14px; border-top: 1px solid var(--line); }
.edit h3 { margin: 0 0 4px; }
.omrow { display: flex; gap: 8px; flex-wrap: wrap; }
</style>
