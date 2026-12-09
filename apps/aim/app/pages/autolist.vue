<template>
  <div>
    <h1>Daily list</h1>
    <p class="sub">The Recommend list can build itself. Keep a list of the models Malaysia likes and set the rules once. One press picks the day's models and their best cars, bidding and One price together, into the <NuxtLink to="/offer" class="ac">Recommend list</NuxtLink>. Your own picks stay. Then check the prices and press Publish.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>

    <template v-else>
      <div class="card sect">
        <div class="row wrap" style="gap: 12px; justify-content: space-between; align-items: center">
          <div>
            <h2 style="margin: 0 0 4px">Today's pick</h2>
            <div class="muted small">{{ s.last_run_at ? 'Built ' + fmtMytDateTime(s.last_run_at) + ' MYT: ' + (s.last_run_models || []).length + ' models, ' + pickedCars + ' cars.' : 'Not built yet.' }}</div>
          </div>
          <div class="row wrap" style="gap: 8px">
            <button class="btn ghost sm" :disabled="busy || !(s.last_run_models || []).length" @click="clearPicks">Take the auto picks off</button>
            <button class="btn" :disabled="busy" @click="build()">{{ s.last_run_at ? 'Build again (new random models)' : 'Build today\'s list now' }}</button>
          </div>
        </div>
        <div v-if="(s.last_run_models || []).length" class="picks">
          <div v-for="m in s.last_run_models" :key="m.id" class="pk">
            <div style="min-width: 0"><b>{{ m.brand }} {{ m.model }}</b><div class="muted small">{{ m.cars }} car{{ m.cars === 1 ? '' : 's' }}</div></div>
            <select :value="''" :disabled="busy" :aria-label="'Swap ' + m.model" @change="swap(m.id, ($event.target as HTMLSelectElement).value)">
              <option value="">Swap model</option>
              <option v-for="f in swapChoices" :key="f.id" :value="f.id">{{ f.brand }} {{ f.model }} ({{ f.pass_bid + f.pass_op }})</option>
            </select>
          </div>
        </div>
        <div v-if="(s.last_run_models || []).length" style="margin-top: 12px"><NuxtLink to="/offer" class="btn sm lnk">Open the Recommend list: check prices and publish</NuxtLink></div>
      </div>

      <div class="card sect">
        <div class="row wrap" style="gap: 12px; justify-content: space-between; align-items: center">
          <div style="min-width: 0; flex: 1 1 320px">
            <h2 style="margin: 0 0 4px">Build it every morning</h2>
            <div class="muted small">When this is On, the list is built by itself at 08:00 Malaysia time and staff get an alert: "Today's Recommend list is ready". You still check the prices, press Publish and send the link to the AP holders.</div>
            <div class="muted small" style="margin-top: 4px">{{ s.last_auto_at ? 'Last morning run: ' + fmtMytDateTime(s.last_auto_at) + ' MYT (' + (s.last_auto_note || 'done') + ').' : 'It has not run by itself yet.' }}</div>
          </div>
          <div class="seg" role="group" aria-label="Build every morning"><button type="button" :class="{ on: s.auto_on }" :disabled="busy" @click="setAuto(true)">On</button><button type="button" :class="{ on: !s.auto_on }" :disabled="busy" @click="setAuto(false)">Off</button></div>
        </div>
      </div>

      <div class="card sect">
        <h2>The rules</h2>
        <p class="muted small" style="margin: 0 0 12px">Every number can be changed. They apply the next time you build.</p>
        <div class="g4">
          <label class="f">Models each day<NumInput v-model="s.models_per_day" aria-label="Models each day" /></label>
          <label class="f">Cars per model<NumInput v-model="s.cars_per_model" aria-label="Cars per model" /></label>
          <label class="f">Mileage up to (km, empty = no limit)<NumInput v-model="s.max_km" aria-label="Maximum mileage" placeholder="No limit" /></label>
          <label class="f">A model waits (days) before it comes again<NumInput v-model="s.cooldown_days" aria-label="Days a model waits" /></label>
          <label class="f">Skip cars closing within (hours)<NumInput v-model="s.skip_hours" aria-label="Skip cars closing within hours" /></label>
          <label class="f">Which cars first<select v-model="s.order_by" aria-label="Which cars first"><option value="km">Lowest mileage</option><option value="year">Newest year</option><option value="random">Random</option></select></label>
          <label class="f">Type of sale<select v-model="s.kinds" aria-label="Type of sale"><option value="both">Bidding + One price</option><option value="bid">Bidding only</option><option value="one_price">One price only</option></select></label>
          <label class="f">Cars without a saved docket<select v-model="s.need_docket" aria-label="Cars without a saved docket"><option :value="false">Include them</option><option :value="true">Leave them out</option></select></label>
        </div>
        <div class="f" style="margin-top: 14px">Auction grades to include
          <div class="chips" role="group" aria-label="Auction grades">
            <button v-for="g in GRADES" :key="g[0]" type="button" class="gc" :class="{ on: s.grades.includes(g[0]) }" :aria-pressed="s.grades.includes(g[0])" @click="toggleGrade(g[0])">{{ g[1] }}</button>
          </div>
        </div>
        <div class="row wrap" style="gap: 10px; margin-top: 14px; justify-content: flex-start">
          <button class="btn" :disabled="busy" @click="saveRules">Save the rules</button>
          <button class="btn ghost" :disabled="busy" @click="presets">Back to the standard rules</button>
          <span class="muted small">Standard: 5 models, 5 cars each, up to 30,000 km, grades 4.5 / 5 / 6, both types, cars without a docket included.</span>
        </div>
      </div>

      <div class="card sect">
        <div class="row wrap" style="gap: 10px; justify-content: space-between; align-items: center">
          <h2 style="margin: 0">Favourite models <span class="muted small">{{ favs.filter((f) => f.active).length }} on · {{ passTotal }} cars pass the rules now</span></h2>
        </div>
        <div class="row wrap addrow">
          <select v-model="nb" aria-label="Make" @change="nm = ''; loadModels(nb).catch(listError)"><option value="">Make</option><option v-for="b in brands" :key="b" :value="b">{{ b }}</option></select>
          <select v-model="nm" aria-label="Model" :disabled="!nb"><option value="">{{ !nb ? 'Choose a make first' : modelsLoading ? 'Loading models ...' : 'Model' }}</option><option v-for="m in models" :key="m" :value="m">{{ m }}</option></select>
          <button class="btn" :disabled="busy || !nb || !nm" @click="addFav">Add the model</button>
        </div>
        <div v-if="!favs.length" class="muted" style="margin-top: 12px">No model yet. Choose a make and a model above.</div>
        <div v-else class="flist">
          <div class="fh"><span></span><span>Model</span><span class="r">Open cars</span><span class="r">Pass the rules</span><span>Last picked</span><span></span></div>
          <div v-for="f in favs" :key="f.id" class="fr" :class="{ off: !f.active }">
            <input type="checkbox" class="ck" :checked="f.active" :aria-label="'Use ' + f.model" @change="setActive(f, ($event.target as HTMLInputElement).checked)" />
            <b>{{ f.brand }} {{ f.model }}</b>
            <span class="r"><small class="muted">Open </small>{{ f.open_bid + f.open_op }}<small class="muted"> ({{ f.open_bid }} bidding, {{ f.open_op }} One price)</small></span>
            <span class="r"><small class="muted">Pass </small><b :class="{ warn: f.active && !(f.pass_bid + f.pass_op) }">{{ f.active ? f.pass_bid + f.pass_op : '–' }}</b></span>
            <span class="muted small">{{ f.last_picked_on ? ago(f.last_picked_on) : 'never' }}</span>
            <button class="btn ghost sm" :disabled="busy" @click="removeFav(f)">Remove</button>
          </div>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const err = ref(''), msg = ref(''), busy = ref(false), loading = ref(true)
const GRADES: [string, string][] = [['S', 'S'], ['6', '6'], ['5', '5'], ['4.5', '4.5'], ['4', '4'], ['3.5', '3.5'], ['3', '3'], ['R', 'R']]
const STANDARD = { models_per_day: 5, cars_per_model: 5, max_km: 30000, grades: ['4.5', '5', '6'], cooldown_days: 3, skip_hours: 6, order_by: 'km', kinds: 'both', need_docket: false }
const s = reactive<any>({ ...STANDARD, last_run_at: null, last_run_models: [] })
const favs = ref<any[]>([])
const pickedCars = computed(() => (s.last_run_models || []).reduce((a: number, m: any) => a + Number(m.cars || 0), 0))
const passTotal = computed(() => favs.value.filter((f) => f.active).reduce((a, f) => a + f.pass_bid + f.pass_op, 0))
const swapChoices = computed(() => favs.value.filter((f) => f.active && f.pass_bid + f.pass_op > 0 && !(s.last_run_models || []).some((m: any) => m.id === f.id)))
const ago = (d: string) => { const n = Math.round((Date.now() - new Date(d + 'T00:00:00').getTime()) / 86400000); return n <= 0 ? 'today' : n === 1 ? 'yesterday' : n + ' days ago' }

// the make and model lists for "add a model": the models of both types of sale
const bo = useCarFilterOptions(), po = useCarFilterOptions()
const brands = computed(() => [...new Set([...bo.brands.value, ...po.brands.value])].sort())
const models = computed(() => [...new Set([...bo.models.value, ...po.models.value])].sort((a, b) => a.localeCompare(b, 'en', { numeric: true })))
const modelsLoading = computed(() => bo.modelsLoading.value || po.modelsLoading.value)
const loadModels = (b: string) => quietly(() => Promise.all([bo.loadModels('bidding', b), po.loadModels('one_price', b)]))
const nb = ref(''), nm = ref('')
const listError = (e: any) => { err.value = 'The make and model lists could not be loaded: ' + e.message }

async function loadAll() {
  const [a, b] = await Promise.all([db.from('auto_pick_settings').select('*').maybeSingle(), db.rpc('auto_pick_stats')])
  if (a.error) throw a.error
  if (b.error) throw b.error
  if (a.data) Object.assign(s, a.data)
  favs.value = b.data || []
}
async function run(fn: () => Promise<void>) {
  busy.value = true; err.value = ''; msg.value = ''
  try { await fn() } catch (e: any) { err.value = /does not exist|schema cache/i.test(e.message) ? 'Run migration 113 in the Supabase SQL editor first.' : e.message } finally { busy.value = false }
}
const build = (ids: string[] | null = null) => run(async () => {
  const { data, error } = await db.rpc('auto_pick_build', { p_model_ids: ids })
  if (error) throw error
  msg.value = `Done: ${data.models.length} models, ${data.cars} cars are in the Recommend list now. Open it to check the prices and publish.`
  await loadAll()
})
function swap(oldId: string, newId: string) {
  if (!newId) return
  build((s.last_run_models || []).map((m: any) => (m.id === oldId ? newId : m.id)))
}
async function clearPicks() {
  if (!await askYes('Take the cars the machine picked off the Recommend list? Your own picks stay.', { title: 'Take the auto picks off', ok: 'Take them off' })) return
  await run(async () => { const { error } = await db.rpc('auto_pick_clear'); if (error) throw error; msg.value = 'The auto picks are off the Recommend list.'; await loadAll() })
}
const setAuto = (v: boolean) => run(async () => {
  const { error } = await db.from('auto_pick_settings').update({ auto_on: v }).eq('id', true)
  if (error) throw new Error(/auto_on|schema cache/i.test(error.message) ? 'Run migration 115 in the Supabase SQL editor first.' : error.message)
  s.auto_on = v; msg.value = v ? 'On: the list will be built every morning at 08:00 Malaysia time.' : 'Off: the list is built only when you press the button.'
})
const toggleGrade = (g: string) => { s.grades = s.grades.includes(g) ? s.grades.filter((x: string) => x !== g) : [...s.grades, g] }
const saveRules = () => run(async () => {
  if (!s.grades.length) throw new Error('Choose at least one grade.')
  const { error } = await db.from('auto_pick_settings').update({ models_per_day: s.models_per_day || 5, cars_per_model: s.cars_per_model || 5, max_km: s.max_km || null, grades: s.grades, cooldown_days: s.cooldown_days ?? 3, skip_hours: s.skip_hours ?? 6, order_by: s.order_by, kinds: s.kinds, need_docket: s.need_docket }).eq('id', true)
  if (error) throw error
  msg.value = 'The rules are saved.'; await loadAll()
})
const presets = () => { Object.assign(s, { ...STANDARD, grades: [...STANDARD.grades] }); msg.value = 'The standard rules are filled in. Press "Save the rules" to keep them.' }
const addFav = () => run(async () => {
  const { error } = await db.from('favourite_models').insert({ brand: nb.value, model: nm.value })
  if (error) throw new Error(/duplicate/i.test(error.message) ? nb.value + ' ' + nm.value + ' is already on the list.' : error.message)
  nm.value = ''; await loadAll()
})
const setActive = (f: any, v: boolean) => run(async () => { const { error } = await db.from('favourite_models').update({ active: v }).eq('id', f.id); if (error) throw error; f.active = v; await loadAll() })
async function removeFav(f: any) {
  if (!await askYes(`Remove ${f.brand} ${f.model} from the favourite models?`, { title: 'Remove the model', ok: 'Remove', danger: true })) return
  await run(async () => { const { error } = await db.from('favourite_models').delete().eq('id', f.id); if (error) throw error; await loadAll() })
}

onMounted(async () => {
  quietly(() => Promise.all([bo.loadBrands('bidding'), po.loadBrands('one_price')])).catch(listError)      // quietly: the lists fill in behind the page, no loading box
  try { await loadAll() } catch (e: any) { err.value = /does not exist|schema cache/i.test(e.message) ? 'Run migration 113 in the Supabase SQL editor first.' : e.message } finally { loading.value = false }
})
</script>

<style scoped>
.sect { margin-bottom: 16px; }
.sect h2 { margin: 0 0 12px; font-size: 16px; }
.g4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; align-items: end; }
.f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; align-content: end; min-width: 0; }
.f input:not(.ck), .f select, .addrow select, .pk select { height: 40px; box-sizing: border-box; width: 100%; }
.f :deep(input) { height: 40px; box-sizing: border-box; width: 100%; }
.ck { width: 20px; height: 20px; flex: none; accent-color: var(--ac); }
.ck2 .row { flex-wrap: wrap; } .ck2 .row span { min-width: 0; overflow-wrap: anywhere; }
.ck2 { align-content: end; } .ck2 > span:first-child { line-height: 1.3; } .ck2 .row { min-height: 40px; }
.seg { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; flex: none; }
.seg button { min-height: 40px; min-width: 72px; padding: 0 18px; background: transparent; color: var(--mu); border: 0; font-weight: 700; cursor: pointer; }
.seg button.on { background: var(--ac); color: var(--onac, #1a0b05); }
.chips { display: flex; flex-wrap: wrap; gap: 8px; }
.gc { min-height: 40px; padding: 0 16px; border-radius: 999px; border: 1px solid var(--line); background: transparent; color: var(--mu); font-weight: 600; cursor: pointer; }
.gc.on { background: var(--ac); border-color: var(--ac); color: var(--onac, #1a0b05); }
.picks { display: grid; grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); gap: 10px; margin-top: 14px; }
.pk { display: grid; gap: 8px; border: 1px solid var(--line); border-radius: 12px; padding: 10px 12px; background: var(--s1); }
.addrow { gap: 10px; margin: 12px 0 4px; justify-content: flex-start; align-items: center; } .addrow select { width: auto; min-width: 180px; flex: 1 1 180px; max-width: 320px; }
.flist { margin-top: 10px; }
.fh, .fr { display: grid; grid-template-columns: 28px minmax(0, 1.3fr) minmax(0, 1.6fr) minmax(0, .8fr) minmax(0, .8fr) 90px; gap: 10px; align-items: center; padding: 10px 0; border-top: 1px solid var(--line); }
.fh { color: var(--mu); font-size: 12px; border-top: 0; } .fr small { font-size: 12px; }
.r { text-align: left; } .fh .r { text-align: left; }
.fr.off { opacity: .55; }
.warn { color: var(--warn, #ffb347); }
.lnk { text-decoration: none; display: inline-flex; align-items: center; }
.fh span:nth-child(n+3) { display: block; }
@media (max-width: 900px) { .g4 { grid-template-columns: 1fr 1fr; } }
@media (max-width: 700px) {
  .fh { display: none; }
  .fr { grid-template-columns: 28px minmax(0, 1fr) auto; row-gap: 4px; }
  .fr > b:first-of-type { grid-column: 2; } .fr > .r, .fr > .muted { grid-column: 2 / 4; } .fr > .btn { grid-column: 3; grid-row: 1; }
}
@media (max-width: 520px) { .g4 { grid-template-columns: 1fr; } }
</style>
