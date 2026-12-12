<template>
  <form class="card" aria-label="Invoice details" @submit.prevent="save">
    <h2>Invoice details<template v-if="order.invoice_no"> · {{ order.invoice_no }}</template></h2>
    <p class="muted small">Filled from the auction data where it is known. Check every line against the export papers before the invoice goes out.<template v-if="!order.invoiced_on && info.next_no"> It will be numbered <b>{{ info.next_no }}</b>.</template></p>
    <p v-if="!info.company_ok" class="warnline">The company or bank information is not filled in yet: <NuxtLink to="/company" class="ac">Company profile</NuxtLink>.</p>
    <p v-if="missing.length" class="warnline">Not filled in: {{ missing.join(', ') }}. The dealer's own details are not typed here: add them under <NuxtLink :to="co?.companies?.length ? '/aps?tab=dealers' : '/aps'" class="ac">AP holders</NuxtLink>. The colour code is optional and is left off the invoice when empty.</p>
    <p v-if="fileId" class="muted small">The car information is typed once, on the car file, and only shown here. Anything missing is filled in on Car progress.<template v-if="hub"> To change them: <NuxtLink :to="'/japan/' + fileId" class="ac">Car progress</NuxtLink>.</template></p>
    <p v-if="info.same_chassis.length" class="err">The same chassis number is also on: {{ info.same_chassis.join(', ') }}.</p>
    <div class="omgrid">
      <label v-for="x in FIELDS" :key="x[0]" class="f"><span class="flbl"><span class="ft">{{ x[1] }}</span><em v-if="fromFile(x[0])" class="fsrc" title="Comes from the car file">car file</em></span><NumInput v-if="NUMS.includes(x[0])" :model-value="num(f[x[0]])" :disabled="locked || fromFile(x[0])" @update:model-value="f[x[0]] = $event == null ? '' : String($event)" /><input v-else v-model="f[x[0]]" :disabled="locked || fromFile(x[0])" /></label>
      <label class="f">Port of loading<select v-model="f.loading_port" :disabled="locked"><option v-for="p in ports('loading')" :key="p" :value="p">{{ p }}</option></select></label>
      <label class="f">Port of discharge<select v-model="f.discharge_port" :disabled="locked"><option v-for="p in ports('discharge')" :key="p" :value="p">{{ p }}</option></select></label>
      <label class="f">Shipping term<input v-model="f.ship_term" :disabled="locked" /></label>
    </div>
    <div v-if="co?.companies?.length" class="compick">
      <label class="f">Invoice made out to ({{ co.dealer }})
        <select :value="coValue" :disabled="locked || coBusy" @change="pick(($event.target as HTMLSelectElement).value)">
          <option v-if="!co.self && !co.chosen && co.companies.length > 1" value="">Pick one</option>
          <option v-if="!ownCo" value="__self">{{ co.dealer }} (the dealer itself)</option>
          <option v-for="c in coList" :key="c.id" :value="c.id">{{ c.name }}{{ c.reg_no ? ' · ' + c.reg_no : '' }}{{ c.id === ownCo?.id ? ' (the dealer itself)' : '' }}</option>
        </select>
      </label>
      <p v-if="co.needs_pick" class="warnline">This dealer has several companies. Pick the one for this invoice before it is issued.</p>
      <p v-if="coErr" class="err">{{ coErr }}</p>
    </div>
    <p class="muted small billed">Billed to: <b>{{ info.buyer.company }}</b>. Their address, registration number, contact and phone are changed in <template v-if="co?.companies?.length"><NuxtLink to="/aps?tab=dealers" class="ac">Dealers &amp; companies</NuxtLink></template><NuxtLink v-else to="/aps" class="ac">AP holders</NuxtLink>.</p>
    <label v-if="!locked && order.invoiced_on" class="omrow small" style="margin-bottom: 10px"><input v-model="latest" type="checkbox" /> also take the latest Japan company details, logo and signature</label>
    <div class="omrow omactions">
      <button v-if="!locked" class="btn omb" :disabled="busy || (!changed && !order.invoiced_on)">Save invoice</button>
      <slot name="actions" />
    </div>
    <p v-if="!locked && order.invoiced_on" class="muted small" style="margin-top: 8px">The invoice is issued: saving changes what it prints and tells the dealer.</p>
    <p v-else-if="locked && order.status === 'open'" class="muted small" style="margin-top: 8px">The invoice is issued: only an admin can change it.</p>
  </form>
</template>

<script setup lang="ts">
const props = defineProps<{ order: any; info: any; isAdmin: boolean; busy?: boolean; fileId?: string | null; hub?: boolean }>()
const emit = defineEmits<{ save: [args: { p: Record<string, string>; latest: boolean }]; changed: []; dirty: [v: boolean] }>()
const db = useDb()
// the dealer's companies: the invoice is made out to one of them (a dealer with a single company needs no pick)
const co = ref<any>(null), coErr = ref(''), coBusy = ref(false)
async function loadCo() {
  const r = await db.rpc('money_inv_companies', { p_order: props.order.id })
  co.value = r.error ? null : r.data
}
watch(() => [props.order.id, props.order.company_id, props.info.buyer?.company], loadCo, { immediate: true })
// what the box shows: the dealer itself when that was chosen, else the company picked, else the dealer's only company (the default), else nothing yet
// the dealer's own company is often also saved as one of its companies (same name): then it is the "dealer itself" choice, shown first, not a second line
const nameKey = (t: string) => (t || '').toLowerCase().replace(/\s+/g, ' ').trim()
const ownCo = computed(() => co.value?.companies?.find((c: any) => nameKey(c.name) === nameKey(co.value.dealer)) || null)
const coList = computed(() => [...(co.value?.companies || [])].sort((a: any, b: any) => (a.id === ownCo.value?.id ? -1 : b.id === ownCo.value?.id ? 1 : 0)))
const coValue = computed(() => (co.value?.self && !ownCo.value ? '__self' : co.value?.self ? ownCo.value.id : co.value?.chosen || (co.value?.companies?.length === 1 ? co.value.companies[0].id : '')))
async function pick(id: string) {
  if (!id) return
  coBusy.value = true; coErr.value = ''
  const r = id === '__self' ? await db.rpc('money_inv_bill_dealer', { p_order: props.order.id }) : await db.rpc('money_inv_company_set', { p_order: props.order.id, p_company: id })
  coBusy.value = false
  if (r.error) { coErr.value = r.error.message; await loadCo(); return }
  emit('changed')
}
const FROM_FILE = ['make', 'model', 'grade', 'first_reg', 'chassis', 'engine_no', 'model_code', 'engine_cc', 'fuel', 'color', 'color_code', 'mileage_km', 'seats']
const fromFile = (k: string) => !!props.fileId && FROM_FILE.includes(k)
const FIELDS: [string, string][] = [['make', 'Make'], ['model', 'Model'], ['grade', 'Grade'], ['first_reg', 'First registration (e.g. DEC 2023)'], ['chassis', 'Chassis number'], ['engine_no', 'Engine number'], ['model_code', 'Model code'], ['engine_cc', 'Engine size (cc)'], ['fuel', 'Fuel'], ['color', 'Colour'], ['color_code', 'Colour code'], ['mileage_km', 'Mileage at auction (km)'], ['seats', 'Seats']]
const NUMS = ['engine_cc', 'mileage_km']
const num = (v: string | undefined) => { const n = Number(String(v ?? '').replace(/[^\d.]/g, '')); return v === '' || v == null || Number.isNaN(n) ? null : n }
const f = reactive<Record<string, string>>({}), latest = ref(false)
watch(() => props.info, () => { for (const [k, val] of Object.entries(props.info.car || {})) f[k] = String(val ?? ''); latest.value = false }, { immediate: true })
const locked = computed(() => props.order.status !== 'open' || (!!props.order.invoiced_on && !props.isAdmin))
const ports = (k: 'loading' | 'discharge') => { const list: string[] = props.info[k + '_ports'] || [], now = f[k + '_port']; return now && !list.includes(now) ? [now, ...list] : list }
const patch = computed(() => Object.fromEntries(Object.keys(props.info.car || {}).filter((k) => f[k] !== String(props.info.car[k] ?? '')).map((k) => [k, f[k]!])))
const changed = computed(() => Object.keys(patch.value).length > 0)
watch(changed, (v) => emit('dirty', v), { immediate: true })
const missing = computed(() => [
  ...FIELDS.filter(([k]) => k !== 'color_code' && !String(f[k] || '').trim()).map(([, label]) => label.replace(/ \(.*\)/, '').toLowerCase()),
  ...([['address', "the dealer's address"], ['reg_no', "the dealer's registration number"], ['attn', "the dealer's contact person"], ['tel', "the dealer's phone"]] as const).filter(([k]) => !props.info.buyer?.[k]).map(([, label]) => label),
])
const save = () => emit('save', { p: patch.value, latest: latest.value })
</script>
