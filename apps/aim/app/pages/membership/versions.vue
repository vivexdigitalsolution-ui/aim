<template>
  <div style="max-width: 980px">
    <h1>Membership</h1>
    <p class="sub">AIM is the pro version, Partner the lite version. Changes apply to new periods; paid time is never cut.</p>
    <nav class="mtabs"><NuxtLink to="/membership">Members</NuxtLink><NuxtLink to="/membership/settings">Plan settings</NuxtLink><NuxtLink to="/membership/versions" class="on" aria-current="page">Versions</NuxtLink></nav>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else-if="form" class="mform" novalidate @submit.prevent="save">
      <div v-if="!isAdmin" class="mwarn">You can look. Only an admin can change the version settings.</div>
      <div v-if="done" class="okmsg" role="status">{{ done }}</div>
      <div class="onlyphone mseg" role="group" aria-label="Version to show"><button v-for="(v, i) in VERSIONS" :key="v.key" type="button" :class="{ on: col === i }" :aria-pressed="col === i" @click="col = i">{{ v.name }}</button></div>

      <fieldset :disabled="!isAdmin" class="card" :class="'show' + col" style="overflow-x: auto; min-width: 0">
        <table class="mtable vers">
          <thead><tr><th /><th v-for="(v, i) in VERSIONS" :key="v.key" :class="'c' + i">{{ v.name }}</th></tr></thead>
          <tbody>
            <template v-for="g in GROUPS" :key="g.title">
              <tr class="group"><td colspan="3"><b>{{ g.title }}</b></td></tr>
              <tr v-for="row in g.rows" :key="row.key">
                <td>{{ row.label }}<div v-if="row.note" class="muted small">{{ row.note }}</div></td>
                <td v-for="(v, i) in VERSIONS" :key="v.key" :class="['c' + i, { differs: v.key === 'partner' && differs(row) }]">
                  <input v-if="row.type === 'tick'" v-model="form[v.key][row.key]" type="checkbox" :aria-label="`${v.name}: ${row.label}`" />
                  <input v-else-if="row.type === 'tool'" type="checkbox" :checked="form[v.key].tools.includes(row.tool)" :aria-label="`${v.name}: ${row.label}`" @change="flip(v.key, row.tool!)" />
                  <span v-else-if="row.type === 'words'">{{ v.key === 'aim' ? row.aim : row.partner }}</span>
                  <select v-else-if="row.type === 'end'" v-model="form[v.key][row.key]" :aria-label="`${v.name}: ${row.label}`"><option value="free">Move to Free</option><option value="suspend">Suspend account</option></select>
                  <span v-else-if="row.type === 'plans'" class="plans"><label v-for="p in paid" :key="p.id" class="mcheck"><input type="checkbox" :checked="form[v.key].plans_for_sale.includes(p.id)" :aria-label="`${v.name} sells ${p.name}`" @change="sell(v.key, p.id)" />{{ p.name }}</label></span>
                  <input v-else v-model="form[v.key][row.key]" :inputmode="row.type === 'money' || row.type === 'fee' ? 'decimal' : 'numeric'" :placeholder="row.empty" :aria-label="`${v.name}: ${row.label}`" />
                </td>
              </tr>
            </template>
          </tbody>
        </table>
      </fieldset>
      <p class="muted small">The orange line marks where Partner differs from AIM. Plan names, list prices, features, the launch offer and the WhatsApp number stay in Plan settings. The extra screens decide what a dealer is shown; a screen that needs a paid feature still needs the plan.</p>
      <div v-if="isAdmin"><button type="submit" class="btn mmain" style="max-width: 320px" :disabled="busy">{{ busy ? 'Saving ...' : 'Save settings' }}</button></div>
    </form>
  </div>
</template>

<script setup lang="ts">
type Key = 'aim' | 'partner'
const db = useDb()
const { isAdmin, plans, loadPlans } = useAuth()
const loading = ref(true), busy = ref(false), err = ref(''), done = ref(''), form = ref<any>(null), col = ref(1)
const appDays = ref('')
const VERSIONS: { key: Key; name: string }[] = [{ key: 'aim', name: 'AIM' }, { key: 'partner', name: 'Partner' }]
const paid = computed(() => plans.value.filter((p) => p.id !== 'free'))
interface Row { key: string; label: string; type: string; empty?: string; note?: string; tool?: string; aim?: string; partner?: string }
const GROUPS = computed<{ title: string; rows: Row[] }[]>(() => [
  { title: 'Membership', rows: [
    { key: 'trial_on', label: 'Offer a free trial', type: 'tick' },
    { key: 'trial_days', label: 'Free trial (days)', type: 'whole', empty: '' },
    { key: 'trial_end', label: 'Trial ends with no subscription', type: 'end' },
    { key: 'plans_for_sale', label: 'Plans for sale', type: 'plans' },
    { key: 'yearly_on', label: 'Yearly plan', type: 'tick' },
    { key: 'first_months', label: 'First subscription (months)', type: 'whole', empty: '' },
    { key: 'first_price', label: 'First subscription price (RM)', type: 'money', empty: 'Monthly × months' },
    { key: 'month_price', label: 'Monthly price after that (RM)', type: 'money', empty: 'List price' },
    { key: 'offer_on', label: 'Launch offer may be used', type: 'tick' },
  ] },
  { title: 'Renewal and suspension', rows: [
    { key: 'renewal_needs_car', label: 'Renewal needs a car bought', type: 'tick' },
    { key: 'cars_needed', label: 'Cars needed', type: 'whole', empty: '' },
    { key: 'window_months', label: 'Counted within (months)', type: 'whole', empty: 'The current period', note: 'Empty: only the period just ending.' },
    { key: 'no_car_action', label: 'If not met when the period ends', type: 'end' },
    { key: 'inactive_days', label: 'Suspend non-paying dealer after days with no order', type: 'whole', empty: appDays.value ? `${appDays.value} (app setting)` : 'App setting' },
  ] },
  ...(hasTools.value ? [{ title: 'Extra screens', rows: TOOLS.map((t) => ({ key: 'tool_' + t.key, label: t.label, type: 'tool', tool: t.key })) }] : []),
  { title: 'Fees and wording', rows: [
    { key: 'port', label: 'Default port fee (RM)', type: 'fee' },
    { key: 'inland', label: 'Default inland / carrier fee (RM)', type: 'fee' },
    { key: 'apFee', label: 'Default AP fee (RM)', type: 'fee' },
    { key: 'w1', label: 'Name for the agent fee', type: 'words', aim: 'Agent fee & shipping', partner: 'CIF' },
    { key: 'w2', label: 'Name for the inland fee', type: 'words', aim: 'Inland transfer', partner: 'Carrier fee' },
  ] },
])
const hasTools = ref(false)
const FEE: Record<string, string> = { port: 'port_myr', inland: 'inland_myr', apFee: 'ap_fee_myr' }
const FEE_DEF: Record<Key, Record<string, number>> = { aim: { port: 2500, inland: 250, apFee: 10500 }, partner: { port: 0, inland: 0, apFee: 0 } }
const preset = (v: Key, k: string) => (v === 'aim' ? 'offer_' : 'lite_') + FEE[k]
let feesWere = ''
const feeText = () => JSON.stringify(VERSIONS.map((v) => Object.keys(FEE).map((k) => String(form.value[v.key][k]).trim())))
function differs(row: Row) {
  if (row.type === 'words') return true
  if (row.type === 'tool') return form.value.aim.tools.includes(row.tool) !== form.value.partner.tools.includes(row.tool)
  return String(form.value.aim[row.key]) !== String(form.value.partner[row.key])
}
function flip(v: Key, t: string) { const l: string[] = form.value[v].tools; form.value[v].tools = l.includes(t) ? l.filter((x) => x !== t) : [...l, t] }
function sell(v: Key, id: string) {
  const l: string[] = form.value[v].plans_for_sale
  form.value[v].plans_for_sale = l.includes(id) ? l.filter((x) => x !== id) : [...l, id]
}
const text = (x: unknown) => (x == null ? '' : String(Number(x)))
async function load() {
  const [v, s, a, f] = await Promise.all([
    db.from('version_settings').select('*'),
    db.from('membership_settings').select('trial_on,trial_days').maybeSingle(),
    db.from('app_settings').select('inactive_suspend_days').maybeSingle(),
    db.from('calc_presets').select('preset_key,amount').in('preset_key', ['offer_port_myr', 'offer_inland_myr', 'offer_ap_fee_myr', 'lite_port_myr', 'lite_inland_myr', 'lite_ap_fee_myr']),
  ])
  if (f.error) throw f.error
  const saved = Object.fromEntries(((f.data || []) as any[]).map((r) => [r.preset_key, Number(r.amount)]))
  if (v.error) throw v.error
  if (s.error) throw s.error
  appDays.value = String((a.data as any)?.inactive_suspend_days ?? '')
  const out: any = {}
  for (const r of (v.data || []) as any[]) {
    const x: any = { ...r, plans_for_sale: [...r.plans_for_sale] }
    if (r.version === 'aim') { x.trial_on = (s.data as any).trial_on; x.trial_days = (s.data as any).trial_days }       // AIM's trial is kept in Plan settings
    for (const k of ['trial_days', 'first_months', 'first_price', 'month_price', 'cars_needed', 'window_months', 'inactive_days']) x[k] = text(x[k])
    for (const k of Object.keys(FEE)) x[k] = String(saved[preset(r.version, k)] ?? FEE_DEF[r.version as Key][k])
    hasTools.value = Array.isArray(r.tools)
    x.tools = Array.isArray(r.tools) ? [...r.tools] : []
    out[r.version] = x
  }
  form.value = out
  feesWere = feeText()
}
async function save() {
  err.value = ''; done.value = ''
  const p: any = {}
  for (const v of VERSIONS) {
    const x: any = { ...form.value[v.key] }
    for (const g of GROUPS.value) for (const row of g.rows) {
      if (row.type !== 'whole' && row.type !== 'money') continue
      const raw = String(x[row.key] ?? '').trim()
      const optional = ['first_price', 'month_price', 'window_months', 'inactive_days'].includes(row.key)
      if (!raw && optional) { x[row.key] = null; continue }
      if (!(row.type === 'money' ? /^\d+(\.\d{1,2})?$/ : /^\d+$/).test(raw) || !Number(raw)) { err.value = `${v.name}, ${row.label}: enter a number${optional ? ', or leave it empty' : ''}.`; return }
      x[row.key] = Number(raw)
    }
    if (!x.plans_for_sale.length) { err.value = `${v.name}: sell at least one plan.`; return }
    for (const k of Object.keys(FEE)) { if (!/^\d+(\.\d{1,2})?$/.test(String(x[k]).trim())) { err.value = `${v.name}: enter the three default fees as amounts (0 or more).`; return } delete x[k] }
    if (!hasTools.value) delete x.tools
    p[v.key] = x
  }
  busy.value = true
  const { data, error } = await db.rpc('membership_versions_save', { p })
  let feesChanged = false
  if (!error && feeText() !== feesWere) {
    const rows = VERSIONS.flatMap((v) => Object.keys(FEE).map((k) => ({ preset_key: preset(v.key, k), amount: Number(form.value[v.key][k]) })))
    const f = await db.from('calc_presets').upsert(rows, { onConflict: 'preset_key' })
    if (f.error) { busy.value = false; err.value = 'The other settings are saved, but the fees were not: ' + f.error.message; return }
    feesChanged = true
  }
  busy.value = false
  if (error) { err.value = error.message; return }
  try { await load(); done.value = data || feesChanged ? 'Saved.' : 'Nothing has changed.' } catch (e: any) { err.value = e.message }
}
onMounted(async () => { try { await loadPlans(); await load() } catch (e: any) { err.value = isMissing(e) ? 'Versions are not set up yet: run database update 88 (supabase/migrations/88_versions.sql) in the Supabase SQL editor.' : e.message } finally { loading.value = false } })
</script>

<style scoped>
fieldset { border: 1px solid var(--line); margin: 0; }
.vers td:first-child { min-width: 200px; }
.vers input:not([type=checkbox]), .vers select { max-width: 200px; }
.vers input[type=checkbox] { width: 20px; height: 20px; accent-color: var(--ac); }
.vers td.differs { border-left: 3px solid var(--ac); }
.plans { display: flex; gap: 14px; flex-wrap: wrap; }
.onlyphone { display: none; }
@media (max-width: 760px) {
  .onlyphone { display: grid; }
  .vers thead { display: none; }
  .vers td:first-child { min-width: 0; width: 50%; }
  .show0 .c1, .show1 .c0 { display: none; }
}
</style>
