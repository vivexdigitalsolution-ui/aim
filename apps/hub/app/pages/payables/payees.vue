<template>
  <div class="om pyp">
    <div class="pyhead"><h1>Payees</h1><button v-if="!editing" type="button" class="btn omb" @click="addPayee">+ Add payee</button></div>
    <p class="sub">Everyone we pay: auction houses and their venues, platforms, shipping lines, insurers, carriers. The payment term here sets the due date on every new purchase invoice (it can be changed per invoice). A term left blank means "not set yet". Bank accounts are kept per purpose, because one payee can use different accounts (USS: car statement and relisting fee).</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="pytabs" role="tablist" aria-label="Payee type">
        <button v-for="t in TYPES" :key="t.key" type="button" role="tab" :class="{ on: type === t.key }" :aria-selected="type === t.key" @click="type = t.key">{{ t.label }}</button>
      </div>
      <form v-if="editing" class="card pyform" novalidate @submit.prevent="savePayee">
        <h2>{{ f.id ? 'Edit payee' : 'New payee' }}</h2>
        <div class="omgrid">
          <label class="f omwide">Name<input v-model="f.name" placeholder="e.g. USS" /></label>
          <label class="f">Type<select v-model="f.kind"><option v-for="k in KINDS" :key="k.key" :value="k.key">{{ k.label }}</option></select></label>
          <label class="f">Our member no. there<input v-model="f.member_no" /></label>
          <label class="f">Invoiced by (if another company)<input v-model="f.invoiced_by" placeholder="e.g. Autoserver" /></label>
          <label class="f">Currency<select v-model="f.currency"><option>JPY</option><option>USD</option><option>MYR</option></select></label>
          <label class="f">Payment term<select v-model="f.term_kind"><option v-for="t in TERMS" :key="t.key" :value="t.key">{{ t.label }}</option></select></label>
          <label v-if="daysTerm(f.term_kind)" class="f">Days<input v-model="f.term_days" type="number" min="0" max="365" inputmode="numeric" /></label>
          <label class="f omwide">Note<textarea v-model="f.note" rows="2" /></label>
          <label v-if="f.id" class="pychk"><input v-model="f.active" type="checkbox" /> In use</label>
        </div>
        <div class="pyact"><button class="btn omb" :disabled="busy">{{ busy ? 'Saving ...' : 'Save payee' }}</button><button type="button" class="btn ghost" :disabled="busy" @click="editing = false">Cancel</button></div>
      </form>
      <p v-if="!shown.length" class="card muted">No payees of this type yet.</p>
      <div v-for="p in shown" :key="p.id" class="card pyc" :class="{ off: !p.active }">
        <div class="pyt">
          <div class="pyn"><b>{{ p.name }}</b><span class="chip">{{ kindLabel(p.kind) }}</span><span v-if="!p.active" class="chip bad">Not in use</span>
            <span class="muted small">{{ [p.invoiced_by ? 'Invoiced by ' + p.invoiced_by : '', p.member_no ? 'Member ' + p.member_no : '', p.currency !== 'JPY' ? p.currency : ''].filter(Boolean).join(' · ') }}</span></div>
          <div class="pyterm" :class="{ unset: !p.term_kind }">{{ termText(p) }}</div>
          <button type="button" class="ac small pylink" @click="editPayee(p)">Edit</button>
        </div>
        <p v-if="p.note" class="muted small pynote">{{ p.note }}</p>
        <h3>Bank accounts</h3>
        <p v-if="!p.banks.length" class="muted small">None saved yet.</p>
        <div v-for="b in p.banks" :key="b.id" class="pyrow" :class="{ off: !b.active }">
          <span class="pyp1"><b>{{ b.purpose }}</b><span class="muted small">{{ b.venue_id ? venueName(p, b.venue_id) : 'All venues' }}</span></span>
          <span class="pyp2">{{ [b.bank_name, b.branch, b.account_type, b.account_no].filter(Boolean).join(' · ') }}<span class="muted small">{{ b.account_name }}</span></span>
          <button type="button" class="ac small pylink" @click="editBank(p, b)">Edit</button>
        </div>
        <button v-if="!(bf && bf.payee_id === p.id)" type="button" class="ac small pylink" @click="addBank(p)">+ Add bank account</button>
        <form v-if="bf && bf.payee_id === p.id" class="pyinner" novalidate @submit.prevent="saveBank">
          <div class="omgrid">
            <label class="f">Purpose<input v-model="bf.purpose" placeholder="Car statement, Relisting fee ..." /></label>
            <label class="f">Venue<select v-model="bf.venue_id"><option value="">All venues</option><option v-for="v in p.venues" :key="v.id" :value="v.id">{{ v.name }}</option></select></label>
            <label class="f">Bank<input v-model="bf.bank_name" /></label>
            <label class="f">Branch<input v-model="bf.branch" /></label>
            <label class="f">Account type<input v-model="bf.account_type" placeholder="Ordinary / Current" /></label>
            <label class="f">Account no.<input v-model="bf.account_no" inputmode="numeric" /></label>
            <label class="f omwide">Account name<input v-model="bf.account_name" /></label>
            <label v-if="bf.id" class="pychk"><input v-model="bf.active" type="checkbox" /> In use</label>
          </div>
          <div class="pyact"><button class="btn omb" :disabled="busy">Save account</button><button type="button" class="btn ghost" :disabled="busy" @click="bf = null">Cancel</button></div>
        </form>
        <template v-if="p.kind === 'auction' || p.kind === 'platform' || p.venues.length">
          <h3>Venues</h3>
          <p v-if="!p.venues.length" class="muted small">None saved yet.</p>
          <div v-for="v in p.venues" :key="v.id" class="pyrow" :class="{ off: !v.active }">
            <span class="pyp1"><b>{{ v.name }}</b><span class="muted small">{{ v.member_no ? 'Member ' + v.member_no : '' }}</span></span>
            <span class="pyp2">{{ v.term_kind ? termText(v) : 'Same term as ' + p.name }}</span>
            <button type="button" class="ac small pylink" @click="editVenue(p, v)">Edit</button>
          </div>
          <button v-if="!(vf && vf.payee_id === p.id)" type="button" class="ac small pylink" @click="addVenue(p)">+ Add venue</button>
          <form v-if="vf && vf.payee_id === p.id" class="pyinner" novalidate @submit.prevent="saveVenue">
            <div class="omgrid">
              <label class="f">Venue name<input v-model="vf.name" placeholder="e.g. USS Kobe" /></label>
              <label class="f">Member no. (if different)<input v-model="vf.member_no" /></label>
              <label class="f">Own term (blank = same as payee)<select v-model="vf.term_kind"><option value="">Same as {{ p.name }}</option><option v-for="t in TERMS.filter((x) => x.key)" :key="t.key" :value="t.key">{{ t.label }}</option></select></label>
              <label v-if="daysTerm(vf.term_kind)" class="f">Days<input v-model="vf.term_days" type="number" min="0" max="365" inputmode="numeric" /></label>
              <label v-if="vf.id" class="pychk"><input v-model="vf.active" type="checkbox" /> In use</label>
            </div>
            <div class="pyact"><button class="btn omb" :disabled="busy">Save venue</button><button type="button" class="btn ghost" :disabled="busy" @click="vf = null">Cancel</button></div>
          </form>
        </template>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const KINDS = [{ key: 'auction', label: 'Auction house' }, { key: 'platform', label: 'Auction platform' }, { key: 'freight', label: 'Freight' }, { key: 'insurance', label: 'Insurance' }, { key: 'transport', label: 'Inland transport' }, { key: 'other', label: 'Other' }]
const TYPES = [{ key: 'all', label: 'All' }, ...KINDS]
const TERMS = [{ key: '', label: 'Not set yet' }, { key: 'days_after_sale', label: 'Days after the sale' }, { key: 'days_after_invoice', label: 'Days after the invoice date' }, { key: 'end_of_month', label: 'End of the month' }, { key: 'prepaid', label: 'Prepaid (before the B/L)' }, { key: 'on_invoice', label: 'Date printed on the invoice' }]
const kindLabel = (k: string) => KINDS.find((x) => x.key === k)?.label || k
const daysTerm = (k: string) => k === 'days_after_sale' || k === 'days_after_invoice'
const termText = (x: any) => !x.term_kind ? 'Term not set yet' : x.term_kind === 'days_after_sale' ? x.term_days + ' days after the sale' : x.term_kind === 'days_after_invoice' ? x.term_days + ' days after the invoice date' : x.term_kind === 'end_of_month' ? 'End of the month' : x.term_kind === 'prepaid' ? 'Prepaid' : 'Date printed on the invoice'
const list = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(false), type = ref('all')
const shown = computed(() => list.value.filter((p) => type.value === 'all' || p.kind === type.value))
const editing = ref(false), f = ref<any>({}), bf = ref<any>(null), vf = ref<any>(null)
const venueName = (p: any, id: string) => p.venues.find((v: any) => v.id === id)?.name || ''
async function load() {
  const { data, error } = await db.rpc('pay_payees_list')
  loading.value = false
  if (error) { err.value = /pay_payees_list/.test(error.message) ? 'Run supabase/migrations/142_payees.sql in the Supabase SQL Editor first.' : error.message; return }
  err.value = ''; list.value = (data as any[]) || []
}
const blank = () => ({ id: '', name: '', kind: type.value === 'all' ? 'auction' : type.value, member_no: '', invoiced_by: '', currency: 'JPY', term_kind: '', term_days: '', note: '', active: true })
function addPayee() { f.value = blank(); editing.value = true; window.scrollTo({ top: 0, behavior: 'smooth' }) }
function editPayee(p: any) { f.value = { ...p, term_kind: p.term_kind || '', term_days: p.term_days ?? '', invoiced_by: p.invoiced_by || '', member_no: p.member_no || '', note: p.note || '' }; editing.value = true; window.scrollTo({ top: 0, behavior: 'smooth' }) }
async function run(fn: string, payload: any, done: () => void) {
  busy.value = true; err.value = ''
  const { error } = await db.rpc(fn, { p: payload })
  busy.value = false
  if (error) { err.value = error.message; return }
  done(); await load()
}
const savePayee = () => run('pay_payee_save', f.value, () => { editing.value = false })
function addBank(p: any) { bf.value = { id: '', payee_id: p.id, venue_id: '', purpose: '', bank_name: '', branch: '', account_type: '', account_no: '', account_name: '', active: true } }
function editBank(p: any, b: any) { bf.value = { ...b, payee_id: p.id, venue_id: b.venue_id || '', bank_name: b.bank_name || '', branch: b.branch || '', account_type: b.account_type || '', account_name: b.account_name || '' } }
const saveBank = () => run('pay_bank_save', bf.value, () => { bf.value = null })
function addVenue(p: any) { vf.value = { id: '', payee_id: p.id, name: '', member_no: '', term_kind: '', term_days: '', active: true } }
function editVenue(p: any, v: any) { vf.value = { ...v, payee_id: p.id, member_no: v.member_no || '', term_kind: v.term_kind || '', term_days: v.term_days ?? '' } }
const saveVenue = () => run('pay_venue_save', vf.value, () => { vf.value = null })
// "+ Add new payee" on the invoice form comes here with the new-payee box already open
onMounted(() => { if (useRoute().query.add) addPayee() })
onMounted(load)
</script>

<style scoped>
.pyhead { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap }
.pytabs { display: flex; gap: 6px; flex-wrap: wrap; margin: 6px 0 4px }
.pytabs button { border: 1px solid var(--line, #333); background: transparent; color: inherit; border-radius: 999px; padding: 6px 14px; font: inherit; font-size: 13px; cursor: pointer }
.pytabs button.on { background: var(--accent, #ff6a33); border-color: var(--accent, #ff6a33); color: #fff; font-weight: 600 }
.pyc, .pyform { margin: 12px 0; padding: 16px }
.pyc.off, .pyrow.off { opacity: 0.55 }
.pyt { display: flex; align-items: center; gap: 14px; flex-wrap: wrap }
.pyn { flex: 1; min-width: 220px; display: flex; flex-wrap: wrap; align-items: center; gap: 4px 10px }
.pyn b { font-size: 16px }
.pyterm { font-weight: 600 }
.pyterm.unset { color: var(--warn, #f0b23c); font-weight: 400 }
.pynote { margin: 6px 0 0 }
.pyc h3 { font-size: 13px; margin: 14px 0 6px; color: var(--accent, #ff7a45) }
.pyrow { display: grid; grid-template-columns: minmax(140px, 1fr) minmax(0, 2fr) auto; gap: 6px 14px; padding: 8px 0; border-top: 1px solid var(--line, #2e2e2e); align-items: start }
.pyp1, .pyp2 { display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere }
.pylink { background: none; border: 0; padding: 4px 0; cursor: pointer; font: inherit }
.pyinner { margin: 8px 0 4px; padding: 12px; border: 1px solid var(--line, #2e2e2e); border-radius: 10px }
.pyact { display: flex; gap: 10px; margin-top: 12px; flex-wrap: wrap }
.pychk { display: flex; align-items: center; gap: 8px }
@media (max-width: 700px) { .pyrow { grid-template-columns: 1fr auto } .pyp2 { grid-column: 1 / -1; order: 3 } }
</style>
