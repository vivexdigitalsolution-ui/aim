<template>
  <div class="mterms" aria-label="Payment terms">
    <div class="mthead"><b>Payment terms</b><button v-if="!form" type="button" class="btn ghost sm" @click="startNew">+ Add a term</button></div>
    <p v-if="missing" class="muted small">To keep terms on the dealer, run supabase/migrations/166_dealer_terms_ship_to_invite.sql in the Supabase SQL Editor.</p>
    <div v-if="err" class="err" role="alert" style="margin: 6px 0">{{ err }}</div>
    <p v-if="!missing && loaded && !terms.length && !form" class="muted small">No term yet. The first one you add is the main term, used on every new invoice.</p>
    <div v-for="t in terms" :key="t.id" class="mtrow">
      <div class="mtname"><b>{{ termLabel(t.deposit_pct) }}</b><span v-if="t.is_main" class="chip ok">Main</span></div>
      <div class="muted small">{{ describe(t) }}</div>
      <div class="mtacts">
        <button type="button" class="btn ghost sm" :disabled="busy" @click="startEdit(t)">Edit</button>
        <button v-if="!t.is_main" type="button" class="btn ghost sm" :disabled="busy" @click="makeMain(t)">Make main</button>
        <button v-if="!t.is_main" type="button" class="btn ghost sm bad" :disabled="busy" @click="remove(t)">Delete</button>
      </div>
    </div>

    <form v-if="form" class="mtform" novalidate @submit.prevent="save">
      <label class="f">Term
        <select v-model.number="form.pct"><option v-for="p in pcts" :key="p" :value="p">{{ termLabel(p) }}</option></select>
      </label>
      <div class="mtgrid">
        <label class="f">{{ form.pct >= 100 ? 'Payment due' : 'Deposit due' }}, days after the invoice<input v-model.number="form.depDays" inputmode="numeric" /></label>
        <label v-if="form.pct < 100" class="f">Balance due, days before the ETA<input v-model.number="form.balDays" inputmode="numeric" /></label>
      </div>
      <label v-if="!form.main" class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="form.makeMain" type="checkbox" style="width: auto; height: auto" /> Make this the main term (used first on every new invoice)</label>
      <div class="mtacts"><button class="btn sm" :disabled="busy">{{ form.id ? 'Save the term' : 'Add the term' }}</button><button type="button" class="btn ghost sm" @click="form = null">Cancel</button></div>
    </form>
    <p class="muted small" style="margin: 8px 0 0">An invoice starts with the main term. When you issue it you can pick another term, and change the days for that invoice only.</p>
  </div>
</template>

<script setup lang="ts">
import { OM_TERM_PCTS, OM_DEFAULT_DAYS, omTermLabel, omTermName } from '../utils/orderMoney'
const props = defineProps<{ dealerId?: string; apId?: string }>()      // a dealer (with or without a login); apId is the old way, by login
const emit = defineEmits<{ changed: []; missing: [boolean] }>()
const db = useDb()
const terms = ref<any[]>([]), loaded = ref(false), missing = ref(false), err = ref(''), busy = ref(false)
const form = ref<any>(null)
const termLabel = omTermLabel      // used in the template: the page's own name for it
// the standard terms; a saved one with another % (from before) stays selectable while it is edited
const pcts = computed(() => (form.value && !OM_TERM_PCTS.includes(Number(form.value.pct)) ? [Number(form.value.pct), ...OM_TERM_PCTS] : OM_TERM_PCTS))

const describe = (t: any) => Number(t.deposit_pct) >= 100
  ? `Due ${t.deposit_days} day${t.deposit_days === 1 ? '' : 's'} after the invoice`
  : `Deposit due ${t.deposit_days} day${t.deposit_days === 1 ? '' : 's'} after the invoice, balance due ${t.balance_days} day${t.balance_days === 1 ? '' : 's'} before the ETA`

async function load() {
  if (!props.dealerId && !props.apId) { terms.value = []; loaded.value = true; return }
  const r = await db.from('dealer_pay_terms').select('*').eq(props.dealerId ? 'dealer_id' : 'ap_id', (props.dealerId || props.apId)!).order('is_main', { ascending: false }).order('deposit_pct')
  loaded.value = true
  if (r.error) { missing.value = true; terms.value = []; emit('missing', true); return }
  missing.value = false; terms.value = r.data || []; emit('missing', false)
}
const startNew = () => { err.value = ''; form.value = { id: null, pct: 30, depDays: OM_DEFAULT_DAYS.dep, balDays: OM_DEFAULT_DAYS.bal, main: false, makeMain: !terms.value.length } }
const startEdit = (t: any) => { err.value = ''; form.value = { id: t.id, pct: Number(t.deposit_pct), depDays: t.deposit_days, balDays: t.balance_days, main: t.is_main, makeMain: t.is_main } }
async function call(fn: string, args: Record<string, unknown>) {
  busy.value = true; err.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  if (error) { err.value = /duplicate key/.test(error.message) ? 'This dealer already has this term with the same days.' : error.message; return false }
  await load(); emit('changed'); return true
}
async function save() {
  const f = form.value
  const dep = Number(f.depDays), bal = f.pct >= 100 ? 0 : Number(f.balDays)
  if (!(dep >= 0 && dep <= 90 && bal >= 0 && bal <= 90)) { err.value = 'Days are between 0 and 90.'; return }
  if (await call(termFn(), { ...termWho(), p_id: f.id, p_name: omTermName(Number(f.pct), dep, bal), p_pct: Number(f.pct), p_dep_days: dep, p_bal_days: bal, p_main: !!f.makeMain })) form.value = null
}
const makeMain = (t: any) => call(termFn(), { ...termWho(), p_id: t.id, p_name: t.name, p_pct: Number(t.deposit_pct), p_dep_days: t.deposit_days, p_bal_days: t.balance_days, p_main: true })
async function remove(t: any) {
  if (!await askYes(`Delete the term "${omTermLabel(t.deposit_pct)}"? Invoices already issued keep what they were issued with.`, { title: 'Delete term', ok: 'Delete', danger: true })) return
  await call('dealer_term_delete', { p_id: t.id })
}
// by dealer (file 166), or by login (the old way)
const termFn = () => (props.dealerId ? 'dealer_term_set' : 'dealer_term_save')
const termWho = () => (props.dealerId ? { p_dealer: props.dealerId } : { p_ap: props.apId })
watch(() => [props.apId, props.dealerId], load)
onMounted(load)
</script>

<style scoped>
.mthead { display: flex; justify-content: space-between; align-items: center; gap: 8px; margin-bottom: 6px; }
.mtrow { border-top: 1px solid var(--line); padding: 8px 0; }
.mtname { display: flex; align-items: center; gap: 8px; }
.mtacts { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 6px; }
.mtform { border-top: 1px solid var(--line); padding-top: 8px; margin-top: 4px; }
.mtgrid { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 10px; }
</style>
