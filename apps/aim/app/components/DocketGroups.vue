<template>
  <div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="done" class="okmsg" style="margin-bottom: 10px">{{ done }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading the cars ...</div>

    <template v-else-if="ready">
      <template v-if="view === 'groups'">
        <div class="bar">
          <input v-model="search" placeholder="Search model, grade or chassis code" aria-label="Search" />
          <select v-model="make" aria-label="Make"><option value="">All makes</option><option v-for="m in makes" :key="m" :value="m">{{ m }}</option></select>
          <div class="filters">
            <button v-for="f in FILTERS" :key="f.k" type="button" :class="{ on: filter === f.k }" :aria-pressed="filter === f.k" @click="filter = f.k">{{ f.label }}</button>
          </div>
        </div>
        <div class="card cover">
          <b>Cars with a staff docket: {{ covered.toLocaleString('en-US') }} of {{ totalCars.toLocaleString('en-US') }}</b> <span class="muted small">· biggest groups are listed first</span>
          <div class="meter"><i :style="{ width: (totalCars ? (covered / totalCars) * 100 : 0) + '%' }"></i></div>
        </div>
      </template>

      <div v-if="!shown.length" class="card muted">{{ view === 'saved' ? 'No saved choices yet. Choose a docket under "By car group".' : 'No group matches.' }}</div>
      <div class="glist">
        <div v-for="g in shown" :key="g.key" class="card g">
          <div class="num"><b>{{ g.cars.length }}</b><span>car{{ g.cars.length === 1 ? '' : 's' }}</span></div>
          <div class="nm">
            <b>{{ g.name }}</b>
            <span v-if="g.japanese" class="chip warn">Name still in Japanese</span>
            <button v-if="g.ja" type="button" class="link" @click="rename(g)">{{ g.japanese ? 'Give English name' : 'Edit name' }}</button>
            <div class="muted small">{{ g.meta }}</div>
            <div v-if="g.ja && !g.japanese" class="muted small">USS: {{ g.ja }}</div>
          </div>
          <div class="pickcol">
            <template v-if="g.chosen">
              <div class="sug">
                <div><b>{{ g.chosenDocket?.model || 'Docket no longer in the list' }}</b><div class="muted small">Chosen<template v-if="g.chosen.chosen_name"> by {{ g.chosen.chosen_name }}</template> · {{ fmtMyt(g.chosen.chosen_at).replace(/ \d\d:\d\d.*$/, '') }}</div></div>
              </div>
              <div class="two">
                <button type="button" class="btn ghost" :disabled="busy" @click="togglePick(g)">{{ pickKey === g.key ? 'Close list' : 'Change' }}</button>
                <button type="button" class="btn ghost" :disabled="busy" @click="stop(g)">Stop using</button>
                <button v-if="g.cars.length" type="button" class="btn ghost" @click="seeKey = seeKey === g.key ? '' : g.key">{{ seeKey === g.key ? 'Hide the cars' : 'See the cars' }}</button>
              </div>
            </template>
            <template v-else>
              <div v-if="g.suggestion" class="sug">
                <div><b>{{ g.suggestion.model }}</b><div class="muted small">Suggested<template v-if="g.suggestion.cc"> · {{ g.suggestion.cc }} cc</template> · {{ g.suggestion.year }} list</div></div>
                <button type="button" class="btn" :disabled="busy" @click="use(g, g.suggestion)">Use</button>
              </div>
              <div v-else class="muted small">No suggestion for this group.</div>
              <div class="two">
                <button type="button" class="btn" :class="{ ghost: !!g.suggestion }" :disabled="busy" @click="togglePick(g)">{{ pickKey === g.key ? 'Close list' : g.suggestion ? 'Choose another' : 'Choose docket' }}</button>
                <button type="button" class="btn ghost" @click="seeKey = seeKey === g.key ? '' : g.key">{{ seeKey === g.key ? 'Hide the cars' : 'See the cars' }}</button>
              </div>
            </template>
          </div>

          <div v-if="pickKey === g.key" class="wide">
            <input v-model="term" placeholder="Search this make's dockets (name or code)" aria-label="Search dockets" />
            <div class="opts">
              <button v-for="d in candidates(g.sample, term)" :key="d.id" type="button" class="opt" :disabled="busy" @click="use(g, d)"><b>{{ d.model }}</b><span class="muted small">{{ d.cc ? d.cc + ' cc' : '' }}</span></button>
              <p v-if="!candidates(g.sample, term).length" class="muted small">No docket found. Try fewer words.</p>
            </div>
          </div>
          <div v-if="seeKey === g.key" class="wide cars">
            <NuxtLink v-for="c in g.cars.slice(0, 60)" :key="c.id" :to="c.kind === 'op' ? `/one-price/${c.id}` : `/cars/${c.id}`" class="chip">{{ c.kind === 'op' ? 'One price' : 'Bidding' }} · {{ c.mfg_year || '—' }} · {{ c.venue || '—' }}<template v-if="c.own"> · own docket</template></NuxtLink>
            <span v-if="g.cars.length > 60" class="muted small">and {{ g.cars.length - 60 }} more</span>
          </div>
        </div>
      </div>
      <button v-if="matches.length > shown.length" type="button" class="btn ghost" style="margin-top: 12px; width: 100%" @click="limit += 40">Show more ({{ matches.length - shown.length }})</button>
    </template>
  </div>
</template>

<script setup lang="ts">
import { docketPool, fmtMyt, hasJapanese, isOwnChoice, onePriceGroupKey, trimmedName, type Docket } from '@aim/core'
import type { GroupCar } from '../../../../packages/base/app/composables/useGroupDocket'

const props = defineProps<{ view: 'groups' | 'saved' }>()
const emit = defineEmits<{ (e: 'saved-count', n: number): void }>()
const db = useDb()
const refs = useReference()
const groups = useGroupDocket()
const { candidates } = groups

const loading = ref(true), ready = ref(false), busy = ref(false), err = ref(''), done = ref('')
const cars = shallowRef<(GroupCar & { own: boolean; hint: string | null })[]>([])
const saved = ref(new Map<string, any>())
let dockets = new Map<string, Docket>()
const search = ref(''), make = ref(''), filter = ref<'todo' | 'ja' | 'all'>('todo'), limit = ref(40)
const FILTERS = [{ k: 'todo', label: 'No docket yet' }, { k: 'ja', label: 'Name still in Japanese' }, { k: 'all', label: 'All' }] as const
const pickKey = ref(''), term = ref(''), seeKey = ref('')
watch([search, make, filter, () => props.view], () => { limit.value = 40; pickKey.value = ''; seeKey.value = '' })

/** The cars' groups, biggest first. A saved choice with no open car is listed too. */
const all = computed(() => {
  const map = new Map<string, (GroupCar & { own: boolean; hint: string | null })[]>()
  for (const c of cars.value) { const list = map.get(c.key); if (list) list.push(c); else map.set(c.key, [c]) }
  const keys = new Set([...map.keys(), ...saved.value.keys()])
  return [...keys].map((key) => {
    const list = map.get(key) || [], chosen = saved.value.get(key) || null
    const sample = list.find((c) => c.kind === 'op') || list[0]
    const ja = list.find((c) => c.grade_ja)?.grade_ja as string | undefined
    const japanese = !!sample && sample.kind === 'op' && hasJapanese(sample.grade)
    const years = list.map((c) => c.mfg_year).filter(Boolean)
    // the docket most cars of the group already carry (the rule's or Claude's), else the only one that fits
    const votes = new Map<string, number>()
    for (const c of list) if (c.hint) votes.set(c.hint, (votes.get(c.hint) || 0) + 1)
    const best = [...votes].sort((a, b) => b[1] - a[1])[0]?.[0]
    let suggestion = best ? dockets.get(best) || null : null
    if (!suggestion && sample && !chosen) { const p = docketPool([...dockets.values()], sample as any).pool; if (p.length === 1) suggestion = p[0]! }
    const parts = key.split('|')
    return {
      key, cars: list, chosen, chosenDocket: chosen ? dockets.get(chosen.docket_id) || null : null, sample, ja, japanese, suggestion,
      brand: sample?.brand || String(chosen?.label || '').split(' ')[0] || '',
      name: !sample ? chosen?.label || key : sample.kind === 'op' ? `${sample.brand} ${carName(sample)}` : `${sample.brand} ${sample.model}`,
      meta: [parts[3], sample?.engine_cc ? Number(sample.engine_cc).toLocaleString('en-US') + ' cc' : '', parts[6] === 'MT' ? 'Manual' : parts[6] === 'AT' ? 'Auto' : '', years.length ? (Math.min(...years) === Math.max(...years) ? years[0] : `${Math.min(...years)}–${Math.max(...years)}`) : 'none open now'].filter(Boolean).join(' · '),
      covered: chosen ? list.length : list.filter((c) => c.own).length,
    }
  }).sort((a, b) => b.cars.length - a.cars.length || a.name.localeCompare(b.name))
})
type Group = (typeof all.value)[number]
function carName(o: any) {
  const m = String(o.model || ''), v = String(o.grade || '')
  return trimmedName(m, / HYBRID$/i.test(m) && /^HYBRID /i.test(v) ? v.slice(7) : v)
}
const makes = computed(() => [...new Set(all.value.map((g) => g.brand).filter(Boolean))].sort())
const totalCars = computed(() => cars.value.length)
const covered = computed(() => all.value.reduce((s, g) => s + g.covered, 0))
const matches = computed(() => {
  if (props.view === 'saved') return all.value.filter((g) => g.chosen)
  const words = search.value.trim().toUpperCase().split(/\s+/).filter(Boolean)
  return all.value.filter((g) => g.cars.length
    && (filter.value === 'all' || (filter.value === 'todo' ? !g.chosen : g.japanese))
    && (!make.value || g.brand === make.value)
    && words.every((w) => `${g.name} ${g.meta} ${g.ja || ''}`.toUpperCase().includes(w)))
})
const shown = computed(() => matches.value.slice(0, limit.value))
watch(() => saved.value.size, (n) => { if (ready.value) emit('saved-count', n) })

async function paged(build: () => any) {
  const out: any[] = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999)
    if (error) throw error
    out.push(...(data || []))
    if ((data || []).length < 1000) return out
  }
}

async function load() {
  const r = await refs.load()
  dockets = new Map(r.dockets.map((d) => [d.id, d]))
  const choices = await paged(() => db.from('docket_groups').select('*').order('key'))
  const [open, decisions] = await Promise.all([groups.openCars(), paged(() => db.from('lot_docket_decisions').select('lot_id,status,docket_id,rule_docket_id,ai_docket_id,reason').order('lot_id'))])
  const byLot = new Map(decisions.map((d) => [d.lot_id, d]))
  cars.value = open.map((c) => {
    const d = c.kind === 'bid' ? byLot.get(c.id) : { docket_id: c.docket_id, reason: c.docket_reason }
    return { ...c, own: isOwnChoice(d?.reason), hint: d?.docket_id || (d as any)?.rule_docket_id || (d as any)?.ai_docket_id || null }
  })
  saved.value = new Map(choices.map((g) => [g.key, g]))
}
onMounted(async () => {
  try { await load(); ready.value = true; emit('saved-count', saved.value.size) }
  catch (e: any) { err.value = /docket_groups|grade_ja|schema cache/.test(e.message) ? 'This screen needs database update 150: run it in the Supabase SQL Editor, then reload.' : e.message }
  finally { loading.value = false }
})

function togglePick(g: Group) { pickKey.value = pickKey.value === g.key ? '' : g.key; term.value = '' }

async function use(g: Group, d: Docket) {
  const n = g.cars.length
  const many = n === 1 ? 'this car' : `all ${n} cars`
  if (!await askYes(`Use the docket "${d.model}" for ${g.name}? It covers ${n ? many + ' listed now, and ' : ''}new ones like it. A car where you chose a different docket keeps its own.`,
    { title: 'Save this docket', ok: n > 1 ? `Use for all ${n} cars like this` : 'Use for cars like this' })) return
  busy.value = true; err.value = ''; done.value = ''
  try {
    const set = await groups.save(d, g.key, g.cars, g.name)
    const next = new Map(saved.value)
    next.set(g.key, { key: g.key, docket_id: d.id, label: g.name, chosen_at: new Date().toISOString(), chosen_name: null })
    saved.value = next; pickKey.value = ''
    done.value = `Saved ${d.model} for ${g.name}: ${set} car${set === 1 ? '' : 's'} now use it.`
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}

async function stop(g: Group) {
  if (!await askYes(`Stop using this docket for ${g.name}? The cars that follow it lose the docket and the duty until one is chosen again.`, { title: 'Stop using this docket?', ok: 'Stop using', danger: true })) return
  busy.value = true; err.value = ''; done.value = ''
  try {
    await groups.stop(g.key, g.cars)
    const next = new Map(saved.value); next.delete(g.key); saved.value = next
    cars.value = cars.value.map((c) => (c.key === g.key && !c.own ? { ...c, hint: null } : c))
    done.value = `Stopped for ${g.name}.`
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}

/** An English name for one USS grade: it changes every car of the model with that grade, and their group keys with it. */
async function rename(g: Group) {
  const ja = g.ja!, first = g.cars.find((c) => c.grade_ja === ja)!
  const typed = await askText(`USS writes: ${ja}. The name is used everywhere this model has the same USS grade.`, { title: 'English grade name', label: 'English name', ok: 'Save name', value: g.japanese ? '' : String(g.sample?.grade || '') })
  if (!typed) return
  const en = typed.trim().replace(/\s+/g, ' ').toUpperCase()
  const moves = new Map<string, string>()
  const renamed = cars.value.map((c) => {
    if (c.kind !== 'op' || c.grade_ja !== ja || c.maker_code !== first.maker_code || c.car_code !== first.car_code) return c
    const next = { ...c, grade: en }, key = onePriceGroupKey(next)!
    if (key !== c.key) moves.set(c.key, key)
    return { ...next, key }
  })
  busy.value = true; err.value = ''; done.value = ''
  try {
    const { error } = await db.rpc('grade_name_save', { p_maker: first.maker_code, p_car: first.car_code, p_ja: ja, p_en: en, p_moves: [...moves].map(([from, to]) => ({ from, to })) })
    if (error) throw error
    const next = new Map(saved.value)
    for (const [from, to] of moves) { const row = next.get(from); if (row && !next.has(to)) { next.delete(from); next.set(to, { ...row, key: to }) } }
    cars.value = renamed; saved.value = next; pickKey.value = ''; seeKey.value = ''
    done.value = `Name saved: ${en}.`
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
</script>

<style scoped>
.bar { display: grid; grid-template-columns: minmax(0, 1fr) 180px auto; gap: 8px; align-items: center; }
.bar input, .bar select { width: 100%; min-width: 0; height: 40px; }
.filters { display: flex; gap: 6px; flex-wrap: wrap; }
.filters button { min-height: 40px; border-radius: 999px; border: 1px solid var(--line); background: none; color: inherit; padding: 0 14px; cursor: pointer; }
.filters button.on { background: var(--acbg); border-color: var(--ac); color: var(--ac2); font-weight: 600; }
.cover { margin: 12px 0; padding: 12px 16px; }
.meter { height: 8px; border-radius: 8px; background: var(--s2); margin-top: 8px; overflow: hidden; } .meter i { display: block; height: 100%; background: var(--ac); }
.glist { display: grid; gap: 10px; }
.g { display: grid; grid-template-columns: 90px minmax(0, 1fr) minmax(0, 1.15fr); gap: 16px; align-items: center; padding: 14px 16px; }
.num { text-align: center; background: var(--s2); border-radius: 12px; padding: 10px 4px; } .num b { display: block; font-size: 24px; line-height: 1.1; } .num span { font-size: 12px; color: var(--mu); }
.nm { min-width: 0; overflow-wrap: anywhere; } .nm > b { font-size: 16px; margin-right: 8px; }
.link { background: none; border: 0; color: var(--mu); text-decoration: underline; cursor: pointer; min-height: 32px; padding: 0 4px; font-size: 12.5px; }
.pickcol { display: grid; gap: 8px; min-width: 0; }
.sug { display: flex; justify-content: space-between; align-items: center; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 8px 8px 12px; min-height: 56px; }
.sug > div { min-width: 0; overflow-wrap: anywhere; }
.two { display: flex; gap: 8px; flex-wrap: wrap; } .two .btn { flex: 1; min-width: 120px; height: 40px; }
.wide { grid-column: 1 / -1; min-width: 0; } .wide input { width: 100%; height: 40px; }
.opts { display: grid; gap: 6px; margin-top: 8px; max-height: 320px; overflow: auto; }
.opt { display: flex; justify-content: space-between; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; cursor: pointer; text-align: left; color: inherit; } .opt:hover { border-color: var(--ac); }
.cars { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; } .cars .chip { white-space: normal; min-height: 32px; }
@media (max-width: 900px) { .g { grid-template-columns: 76px minmax(0, 1fr); } .pickcol { grid-column: 1 / -1; } .bar { grid-template-columns: minmax(0, 1fr) 150px; } .filters { grid-column: 1 / -1; } }
@media (max-width: 560px) { .bar { grid-template-columns: minmax(0, 1fr); } .g { grid-template-columns: 66px minmax(0, 1fr); gap: 10px; padding: 12px; } .num b { font-size: 20px; } }
</style>
