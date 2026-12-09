<template>
  <div style="max-width: 980px">
    <h1>Membership</h1>
    <p class="sub">Plan settings. A new price applies to new purchases and renewals; time already paid keeps its price.</p>
    <nav class="mtabs"><NuxtLink to="/membership">Members</NuxtLink><NuxtLink to="/membership/settings" class="on" aria-current="page">Plan settings</NuxtLink><NuxtLink to="/membership/versions">Versions</NuxtLink></nav>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else-if="form" class="mform" novalidate @submit.prevent="review">
      <div v-if="!isAdmin" class="mwarn">You can look. Only an admin can change the plan settings.</div>
      <div v-else class="mwarn">A change to a feature or limit applies to everyone on that plan as soon as you save.</div>
      <div v-if="done" class="okmsg">{{ done }}</div>

      <!-- a phone shows one plan at a time -->
      <div class="onlyphone mseg three" role="group" aria-label="Plan to show"><button v-for="(p, i) in form.plans" :key="p.id" type="button" :class="{ on: col === i }" :aria-pressed="col === i" @click="col = i">{{ p.name || '—' }}</button></div>

      <fieldset :disabled="!isAdmin" class="card" :class="'show' + col" style="overflow-x: auto; min-width: 0">
        <table class="mtable settings">
          <thead><tr><th /><th v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i">{{ p.name || '—' }}</th></tr></thead>
          <tbody>
            <tr><td>Plan name</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><input v-model="p.name" :aria-label="`Name of plan ${i + 1}`" maxlength="30" /></td></tr>
            <tr><td>Price a month (RM)</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><NumInput v-if="p.id !== 'free'" :model-value="asNum(p.price_month)" decimal :aria-label="`${p.name} price a month`" @update:model-value="p.price_month = $event == null ? '' : String($event)" /><span v-else>0</span></td></tr>
            <tr><td>Price a year (RM)</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><NumInput v-if="p.id !== 'free'" :model-value="asNum(p.price_year)" decimal :aria-label="`${p.name} price a year`" @update:model-value="p.price_year = $event == null ? '' : String($event)" /><span v-else>0</span></td></tr>
            <tr><td>Marked Recommended</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><input v-if="p.id !== 'free'" type="radio" name="rec" :checked="p.recommended" :aria-label="`Recommend ${p.name}`" @change="recommend(p.id)" /></td></tr>
            <tr class="group"><td :colspan="4"><b>Limits</b> <span class="muted">· leave empty for no limit</span></td></tr>
            <tr><td>Calculations a month</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><input v-model="p.calc_limit" inputmode="numeric" placeholder="No limit" :aria-label="`${p.name} calculations a month`" /></td></tr>
            <tr><td>Sourcing requests, in total</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><input v-model="p.sourcing_limit" inputmode="numeric" placeholder="No limit" :aria-label="`${p.name} sourcing requests`" /></td></tr>
            <tr class="group"><td :colspan="4"><b>Features</b></td></tr>
            <tr v-for="r in FEATURE_ROWS" :key="r.key"><td>{{ r.label }}<div v-if="r.note" class="muted small">{{ r.note }}</div></td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i"><input type="checkbox" :checked="p.features.includes(r.key)" :aria-label="`${p.name}: ${r.label}`" @change="tick(p, r.key)" /></td></tr>
            <tr v-for="r in COMING_LATER" :key="r[0]" class="muted"><td>{{ r[0] }} · coming later</td><td v-for="(p, i) in form.plans" :key="p.id" :class="'c' + i">{{ r[i + 1] }}</td></tr>
          </tbody>
        </table>
      </fieldset>

      <div class="boxes">
        <fieldset :disabled="!isAdmin" class="card mform">
          <h2>Free trial</h2>
          <label class="mcheck"><input v-model="form.settings.trial_on" type="checkbox" />Offer a trial</label>
          <div class="mtwo">
            <label>Days<input v-model="form.settings.trial_days" inputmode="numeric" /></label>
            <label>Of the plan<select v-model="form.settings.trial_plan"><option v-for="p in form.plans.filter((x: any) => x.id !== 'free')" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
          </div>
          <p class="muted small">This trial is for AIM dealers; Partner has its own in the Versions tab. Starts by itself at the dealer's <b>first sign-in after approval</b>. Once per dealer. No card. When it ends, the dealer moves to Free. No trial if staff already gave a plan.</p>
        </fieldset>
        <fieldset :disabled="!isAdmin" class="card mform">
          <h2>Launch offer</h2>
          <label class="mcheck"><input v-model="form.settings.offer_on" type="checkbox" />Offer is on</label>
          <label>For the plan<select v-model="form.settings.offer_plan"><option v-for="p in form.plans.filter((x: any) => x.id !== 'free')" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
          <div class="mtwo">
            <label>A month, for 12 monthly payments (RM)<NumInput :model-value="asNum(form.settings.offer_month)" decimal @update:model-value="form.settings.offer_month = $event == null ? '' : String($event)" /></label>
            <label>Or the first year at once (RM)<NumInput :model-value="asNum(form.settings.offer_year)" decimal @update:model-value="form.settings.offer_year = $event == null ? '' : String($event)" /></label>
            <label>Number of dealers<input v-model="form.settings.offer_places" inputmode="numeric" /></label>
          </div>
          <p class="muted small">{{ used }} of {{ form.settings.offer_places }} places used. A dealer takes a place with their first offer payment.</p>
        </fieldset>
      </div>

      <fieldset :disabled="!isAdmin" class="card mform">
        <h2>Upgrade contact</h2>
        <label>WhatsApp number dealers are sent to when they want to upgrade<input v-model="form.settings.upgrade_whatsapp" inputmode="tel" placeholder="e.g. 60123456789" /></label>
        <p class="muted small">With the country code, no plus sign needed (Malaysia starts with 60). Dealers see an "Ask us on WhatsApp" button with this number. Leave it empty to hide the button.</p>
      </fieldset>

      <fieldset :disabled="!isAdmin" class="card mform">
        <h2>Tax (off for now)</h2>
        <label class="mcheck"><input v-model="form.settings.tax_on" type="checkbox" />Charge tax on memberships</label>
        <div class="mtwo">
          <label>Name<input v-model="form.settings.tax_name" maxlength="12" placeholder="SST" /></label>
          <label>Rate (%)<input v-model="form.settings.tax_rate" inputmode="decimal" /></label>
          <label>How it is charged<select v-model="form.settings.tax_mode"><option value="add">Added on top of the price</option><option value="included">Already included in the price</option></select></label>
          <label>Registration number<input v-model="form.settings.tax_number" maxlength="40" placeholder="Your SST registration number" /></label>
        </div>
        <p class="muted small">Leave this off while the company is not registered for the tax: nothing changes anywhere. When you switch it on, the Plans page, the checkout and My membership show the tax, each payment keeps its tax part, and "added on top" raises what a dealer pays (RM199 + 8% = RM214.92). A tax needs its registration number. Ask your accountant before you switch it on.</p>
      </fieldset>

      <fieldset :disabled="!isAdmin" class="card mform">
        <h2>Online payment</h2>
        <label class="mcheck"><input v-model="form.settings.online_on" type="checkbox" />Dealers can pay online (Billplz)</label>
        <p class="muted small">Keep this off until the Billplz keys are in place and a test payment has worked. When it is on, a dealer sees "Pay online" next to the WhatsApp button. The prices above are what they pay; the launch offer applies by itself when it is open to them.</p>
      </fieldset>

      <div v-if="isAdmin"><button type="submit" class="btn mmain" style="max-width: 320px">Check and save changes</button><div class="muted small" style="margin-top: 6px">Before saving, you see a list of what changes.</div></div>
    </form>

    <div v-if="form" class="card" style="margin-top: 14px">
      <h2 style="margin-bottom: 8px">Recent changes</h2>
      <ul style="list-style: none; padding: 0; display: grid; gap: 8px">
        <li v-for="e in history" :key="e.id"><b>{{ dayOf(e.at) }}</b> · {{ e.actor_name }}: {{ e.detail }}</li>
        <li v-if="!history.length" class="muted">No change yet.</li>
      </ul>
    </div>

    <div v-if="changes" class="moverlay" @click.self="!busy && (changes = null)">
      <div class="mdialog" role="dialog" aria-modal="true" aria-label="Check the changes">
        <h2 style="font-size: 20px">Check the changes</h2>
        <ul style="padding-left: 18px; display: grid; gap: 6px"><li v-for="c in changes" :key="c">{{ c }}</li></ul>
        <div v-if="saveError" class="err" role="alert">{{ saveError }}</div>
        <div class="row" style="gap: 8px"><button type="button" class="btn ghost mmain" :disabled="busy" @click="changes = null">Go back</button><button type="button" class="btn mmain" :disabled="busy" @click="save">{{ busy ? 'Saving ...' : 'Save these changes' }}</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin, loadPlans } = useAuth()
const loading = ref(true), busy = ref(false), err = ref(''), done = ref(''), saveError = ref('')
const form = ref<any>(null), saved = ref<any>(null), history = ref<any[]>([]), used = ref(0), col = ref(1)
const changes = ref<string[] | null>(null)

const text = (v: unknown) => (v == null ? '' : String(v))
async function load() {
  const [p, c, s, h, u] = await Promise.all([
    db.from('plans').select('*').order('sort'),
    db.from('calculator_limits').select('*'),
    db.from('membership_settings').select('*').maybeSingle(),
    db.from('membership_events').select('*').eq('event', 'settings').order('at', { ascending: false }).order('id', { ascending: false }).limit(20),
    db.from('membership_state').select('ap_id', { count: 'exact', head: true }).not('offer_taken_at', 'is', null),
  ])
  const bad = [p, c, s, h, u].find((x) => x.error)
  if (bad) throw bad.error
  if ((p.data || []).length !== 3 || !s.data) throw new Error(MEMBERSHIP_MISSING)
  const limit = (tier: string) => { const l: any = (c.data || []).find((x: any) => x.tier === tier); return !l || l.period === 'unlimited' ? '' : String(l.uses) }
  const settings: any = s.data
  form.value = {
    plans: (p.data as any[]).map((x) => ({ id: x.id, name: x.name, price_month: text(Number(x.price_month)), price_year: text(Number(x.price_year)), features: [...x.features], sourcing_limit: text(x.sourcing_limit), calc_limit: limit(x.id), recommended: x.recommended })),
    settings: { trial_on: settings.trial_on, trial_days: text(settings.trial_days), trial_plan: settings.trial_plan, offer_on: settings.offer_on, offer_plan: settings.offer_plan, offer_month: text(Number(settings.offer_month)), offer_year: text(Number(settings.offer_year)), offer_places: text(settings.offer_places), upgrade_whatsapp: settings.upgrade_whatsapp ?? '', online_on: !!settings.online_on, tax_on: !!settings.tax_on, tax_name: settings.tax_name ?? 'SST', tax_rate: text(Number(settings.tax_rate ?? 8)), tax_mode: settings.tax_mode ?? 'add', tax_number: settings.tax_number ?? '' },
  }
  saved.value = JSON.parse(JSON.stringify(form.value))
  history.value = h.data || []; used.value = u.count || 0
}
const recommend = (id: string) => { for (const p of form.value.plans) p.recommended = p.id === id }
function tick(p: any, key: string) { p.features = p.features.includes(key) ? p.features.filter((k: string) => k !== key) : [...p.features, key] }

/** What will change, in words. Stops at the first thing that cannot be saved. */
function review() {
  done.value = ''; err.value = ''; saveError.value = ''
  const a = saved.value, b = form.value, out: string[] = []
  const number = /^\d+(\.\d{1,2})?$/, whole = /^\d+$/
  for (const p of b.plans) {
    if (!p.name.trim()) { err.value = 'Each plan needs a name.'; return }
    if (p.id !== 'free' && (!number.test(p.price_month) || !number.test(p.price_year) || !Number(p.price_month) || !Number(p.price_year))) { err.value = `${p.name}: enter the monthly and yearly price.`; return }
    if ([p.calc_limit, p.sourcing_limit].some((v) => v !== '' && !whole.test(String(v)))) { err.value = `${p.name}: a limit is a whole number, or empty for no limit.`; return }
  }
  const s = b.settings
  if (!whole.test(s.trial_days) || !(+s.trial_days >= 1 && +s.trial_days <= 90)) { err.value = 'Trial days: a number from 1 to 90.'; return }
  if (!number.test(s.offer_month) || !number.test(s.offer_year) || !+s.offer_month || !+s.offer_year || !whole.test(s.offer_places)) { err.value = 'Launch offer: enter both prices and the number of dealers.'; return }
  if (!/^\d+(\.\d{1,2})?$/.test(String(s.tax_rate)) || +s.tax_rate > 30) { err.value = 'Tax rate: a number from 0 to 30.'; return }
  if (s.tax_on && !String(s.tax_number).trim()) { err.value = 'Tax: enter the registration number before switching it on.'; return }
  s.upgrade_whatsapp = String(s.upgrade_whatsapp || '').replace(/\D/g, '')
  if (s.upgrade_whatsapp && (s.upgrade_whatsapp.length < 9 || s.upgrade_whatsapp.length > 15)) { err.value = 'WhatsApp number: 9 to 15 digits with the country code, for example 60123456789.'; return }
  const limit = (v: string) => (v === '' ? 'no limit' : v)
  b.plans.forEach((p: any, i: number) => {
    const o = a.plans[i]
    const say = (what: string, was: string, now: string) => { if (was !== now) out.push(`${o.name} ${what}: ${was} → ${now}`) }
    say('name', o.name, p.name.trim())
    if (p.id !== 'free') { say('price a month', rmShort(o.price_month), rmShort(p.price_month)); say('price a year', rmShort(o.price_year), rmShort(p.price_year)) }
    say('calculations a month', limit(o.calc_limit), limit(String(p.calc_limit)))
    say('sourcing requests', limit(o.sourcing_limit), limit(String(p.sourcing_limit)))
    for (const r of FEATURE_ROWS) say(`· ${r.label}`, o.features.includes(r.key) ? 'on' : 'off', p.features.includes(r.key) ? 'on' : 'off')
    if (p.recommended && !o.recommended) out.push(`${p.name} is now marked Recommended`)
  })
  const names: Record<string, string> = { trial_on: 'Trial', trial_days: 'Trial days', trial_plan: 'Trial plan', offer_on: 'Launch offer', offer_plan: 'Offer plan', offer_month: 'Offer price a month (RM)', offer_year: 'Offer price, first year (RM)', offer_places: 'Offer places', upgrade_whatsapp: 'Upgrade WhatsApp number', online_on: 'Online payment', tax_on: 'Tax', tax_name: 'Tax name', tax_rate: 'Tax rate (%)', tax_mode: 'Tax charged', tax_number: 'Tax registration number' }
  const show = (v: any) => (v === true ? 'on' : v === false ? 'off' : v === '' ? 'not set' : b.plans.find((p: any) => p.id === v)?.name || String(v))
  for (const k of Object.keys(names)) if (String(a.settings[k]) !== String(s[k])) out.push(`${names[k]}: ${show(a.settings[k])} → ${show(s[k])}`)
  if (!out.length) { done.value = 'Nothing has changed.'; return }
  changes.value = out
}
async function save() {
  busy.value = true; saveError.value = ''
  const b = form.value
  const p = {
    plans: b.plans.map((x: any) => ({ ...x, name: x.name.trim(), price_month: +x.price_month || 0, price_year: +x.price_year || 0, calc_limit: String(x.calc_limit), sourcing_limit: String(x.sourcing_limit) })),
    settings: { ...b.settings, trial_days: +b.settings.trial_days, offer_month: +b.settings.offer_month, offer_year: +b.settings.offer_year, offer_places: +b.settings.offer_places, tax_rate: +b.settings.tax_rate, tax_name: b.settings.tax_name.trim(), tax_number: b.settings.tax_number.trim() },
  }
  const { error } = await db.rpc('membership_save_settings', { p })
  busy.value = false
  if (error) { saveError.value = error.message; return }
  changes.value = null
  try { await load(); await loadPlans(); done.value = 'Saved.' } catch (e: any) { err.value = e.message }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = isMissing(e) ? MEMBERSHIP_MISSING : e.message } finally { loading.value = false } })
</script>

<style scoped>
fieldset { border: 1px solid var(--line); margin: 0; }
.settings td:first-child { min-width: 190px; }
.settings input:not([type=checkbox]):not([type=radio]) { max-width: 150px; }
.settings input[type=checkbox], .settings input[type=radio] { width: 20px; height: 20px; accent-color: var(--ac); }
.boxes { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 12px; align-items: start; }
.onlyphone { display: none; }
.mseg.three { grid-template-columns: repeat(3, minmax(0, 1fr)); }
@media (max-width: 760px) {
  .onlyphone { display: grid; }
  .boxes { grid-template-columns: 1fr; }
  .settings thead { display: none; }
  .settings td:first-child { min-width: 0; width: 55%; }
  .show0 :is(.c1, .c2), .show1 :is(.c0, .c2), .show2 :is(.c0, .c1) { display: none; }
}
</style>
