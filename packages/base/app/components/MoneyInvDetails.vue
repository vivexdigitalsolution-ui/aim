<template>
  <form class="card" aria-label="Invoice details" @submit.prevent="save">
    <h2>Invoice details<template v-if="order.invoice_no"> · {{ order.invoice_no }}</template></h2>
    <p class="muted small">Filled from the auction data where it is known. Check every line against the export papers before the invoice goes out.<template v-if="!order.invoiced_on && info.next_no"> It will be numbered <b>{{ info.next_no }}</b>.</template></p>
    <p v-if="!info.company_ok" class="warnline">The Japan company or bank information is not filled in yet: <NuxtLink to="/money/company" class="ac">Japan company</NuxtLink>.</p>
    <p v-if="missing.length" class="warnline">Not filled in: {{ missing.join(', ') }}.</p>
    <p v-if="info.same_chassis.length" class="err">The same chassis number is also on: {{ info.same_chassis.join(', ') }}.</p>
    <div class="omgrid">
      <label v-for="x in FIELDS" :key="x[0]" class="f">{{ x[1] }}<input v-model="f[x[0]]" :disabled="locked" /></label>
      <label class="f">Port of loading<select v-model="f.loading_port" :disabled="locked"><option v-for="p in ports('loading')" :key="p" :value="p">{{ p }}</option></select></label>
      <label class="f">Port of discharge<select v-model="f.discharge_port" :disabled="locked"><option v-for="p in ports('discharge')" :key="p" :value="p">{{ p }}</option></select></label>
      <label class="f">Shipping term<input v-model="f.ship_term" :disabled="locked" /></label>
    </div>
    <p class="muted small">Billed to: <b>{{ info.buyer.company }}</b>. Their address, registration number, contact and phone are changed in <NuxtLink to="/aps" class="ac">AP holders</NuxtLink>.</p>
    <template v-if="!locked">
      <label v-if="order.invoiced_on" class="omrow small" style="margin-bottom: 10px"><input v-model="latest" type="checkbox" /> also take the latest Japan company details, logo and signature</label>
      <button class="btn omb" :disabled="busy || (!changed && !order.invoiced_on)">Save invoice details</button>
      <p v-if="order.invoiced_on" class="muted small" style="margin-top: 8px">The invoice is issued: saving changes what it prints and tells the dealer.</p>
    </template>
    <p v-else-if="order.status === 'open'" class="muted small">The invoice is issued: only an admin can change it.</p>
  </form>
</template>

<script setup lang="ts">
const props = defineProps<{ order: any; info: any; isAdmin: boolean; busy?: boolean }>()
const emit = defineEmits<{ save: [args: { p: Record<string, string>; latest: boolean }] }>()
const FIELDS: [string, string][] = [['make', 'Make'], ['model', 'Model'], ['grade', 'Grade'], ['first_reg', 'First registration (e.g. DEC 2023)'], ['chassis', 'Chassis number'], ['engine_no', 'Engine number'], ['model_code', 'Model code'], ['engine_cc', 'Engine size (cc)'], ['fuel', 'Fuel'], ['color', 'Colour'], ['color_code', 'Colour code'], ['mileage_km', 'Mileage at auction (km)'], ['seats', 'Seats']]
const f = reactive<Record<string, string>>({}), latest = ref(false)
watch(() => props.info, () => { for (const [k, val] of Object.entries(props.info.car || {})) f[k] = String(val ?? ''); latest.value = false }, { immediate: true })
const locked = computed(() => props.order.status !== 'open' || (!!props.order.invoiced_on && !props.isAdmin))
const ports = (k: 'loading' | 'discharge') => { const list: string[] = props.info[k + '_ports'] || [], now = f[k + '_port']; return now && !list.includes(now) ? [now, ...list] : list }
const patch = computed(() => Object.fromEntries(Object.keys(props.info.car || {}).filter((k) => f[k] !== String(props.info.car[k] ?? '')).map((k) => [k, f[k]!])))
const changed = computed(() => Object.keys(patch.value).length > 0)
const missing = computed(() => [
  ...FIELDS.filter(([k]) => !String(f[k] || '').trim()).map(([, label]) => label.replace(/ \(.*\)/, '').toLowerCase()),
  ...([['address', "the dealer's address"], ['reg_no', "the dealer's registration number"], ['attn', "the dealer's contact person"], ['tel', "the dealer's phone"]] as const).filter(([k]) => !props.info.buyer?.[k]).map(([, label]) => label),
])
const save = () => emit('save', { p: patch.value, latest: latest.value })
</script>
