<template>
  <div class="moverlay" @click.self="!busy && emit('close')">
    <form class="mdialog mform" role="dialog" aria-modal="true" aria-label="Give or extend a plan" novalidate @submit.prevent="save">
      <div class="row" style="align-items: flex-start"><div><h2 style="font-size: 20px">Give or extend a plan</h2><div class="muted">{{ name }} · now: {{ now }}</div></div><button type="button" class="btn ghost sm" :disabled="busy" @click="emit('close')">Close</button></div>
      <div class="mtwo">
        <label>Plan<select v-model="f.plan"><option v-for="p in paidPlans" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
        <label>How long<select v-model="f.period"><option value="month">{{ Number(preview?.months) > 1 ? `First subscription (${preview.months} months)` : '1 month' }}</option><option v-if="!ver || ver.yearly_on" value="year">1 year</option><option value="date">Choose the end date</option></select></label>
      </div>
      <label v-if="f.period === 'date'">End date (the whole day)<input v-model="f.end" type="date" :min="todayMyt()" /></label>
      <div class="mseg" role="group" aria-label="Paid or free">
        <button type="button" :class="{ on: f.kind === 'paid' }" :aria-pressed="f.kind === 'paid'" @click="f.kind = 'paid'">Paid</button>
        <button type="button" :class="{ on: f.kind === 'free' }" :aria-pressed="f.kind === 'free'" :disabled="!isAdmin" @click="f.kind = 'free'">Free, no payment (admin)</button>
      </div>
      <template v-if="f.kind === 'paid'">
        <label v-if="preview?.offer_ok" class="mcheck"><input v-model="f.offer" type="checkbox" />Use the launch offer ({{ preview.offer_used }} of {{ preview.offer_places }} places used)</label>
        <div v-else-if="preview?.offer_note" class="muted small">Launch offer: {{ preview.offer_note }}.</div>
        <div class="mtwo">
          <label>Amount received (RM)<NumInput :model-value="asNum(f.amount)" decimal @update:model-value="f.amount = $event == null ? '' : String($event)" @input="typedAmount = true" /></label>
          <label>Date received<input v-model="f.received_on" type="date" :max="todayMyt()" /></label>
          <label>Paid by<select v-model="f.method"><option v-for="(label, k) in PAY_METHODS" :key="k" :value="k">{{ label }}</option></select></label>
          <label>{{ f.method === 'bank' ? 'Bank reference' : 'Reference (if any)' }}<input v-model="f.reference" placeholder="From the bank statement" maxlength="80" /></label>
        </div>
        <div class="muted small">Check the money is in the company account before you save.<template v-if="preview?.expected != null"> The list price for this is {{ rm(preview.expected) }}<template v-if="preview.tax_on && Number(preview.tax) > 0"> ({{ preview.tax_mode === 'add' ? 'price ' + rm(preview.base) + ' + ' : 'includes ' }}{{ preview.tax_name }} {{ Number(preview.tax_rate) }}% {{ rm(preview.tax) }})</template>; another amount needs a note.</template><template v-else> A chosen end date has no list price: write a note.</template></div>
      </template>
      <label v-else>Reason (needed)<input v-model="f.reason" placeholder="For example: tester account" maxlength="200" /></label>
      <label>Note (staff only)<textarea v-model="f.note" rows="2" maxlength="500" /></label>

      <div v-if="f.kind === 'paid' && preview?.blocked" class="mwarn" role="alert">{{ preview.blocked }}. An admin can allow one renewal on the dealer's page.</div>
      <div v-if="previewError" class="err" role="alert">{{ previewError }}</div>
      <template v-else-if="preview">
        <div class="mhappens"><b>What happens when you save</b><br />{{ happens }}</div>
        <div v-if="preview.upgrade && !preview.on_trial" class="mwarn">{{ planLabel(preview.now_plan) }} still had time<template v-if="preview.now_ends"> until {{ dayOf(preview.now_ends) }}</template>. <template v-if="Number(preview.credit) > 0">The unused paid time ({{ rm(preview.credit) }}) is already taken off the price below, and {{ planLabel(f.plan) }} starts today.</template><template v-else>There is no paid time to credit (free time has none).</template><template v-if="preview.needs_admin && !isAdmin"> <b>Only an admin can save this.</b></template></div>
        <div v-if="preview.upgrade && preview.on_trial" class="mwarn">This replaces the {{ planLabel(preview.now_plan) }} trial today. The trial days left are not added on.</div>
        <div v-if="preview.replaces_no_end" class="mwarn">The plan now has no end date. After saving it ends on {{ dayOf(preview.to) }}.</div>
      </template>
      <div v-if="error" class="err" role="alert">{{ error }}</div>
      <button type="submit" class="btn mmain" :disabled="!canSave">{{ busy ? 'Saving ...' : preview && !previewError ? `Save: ${planLabel(f.plan)} until ${dayOf(preview.to)}` : 'Save' }}</button>
    </form>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ apId: string; name: string; now: string; startPlan: string }>()
const emit = defineEmits<{ close: []; saved: [] }>()
const db = useDb()
const { isAdmin, plans, planLabel } = useAuth()
// what the dealer's version sells (database update 88); free time may be any plan
const ver = ref<any>(null)
const paidPlans = computed(() => plans.value.filter((p) => p.id !== 'free' && (f.kind === 'free' || !ver.value || ver.value.plans_for_sale.includes(p.id))))
const f = reactive({ plan: props.startPlan === 'partner' ? 'partner' : 'member', period: 'month', end: '', kind: 'paid', offer: false, amount: '', received_on: todayMyt(), method: 'bank', reference: '', reason: '', note: '' })
const preview = ref<any>(null), previewError = ref(''), error = ref(''), busy = ref(false), typedAmount = ref(false)
let asked = 0, offerChosen = false

const ask = () => ({ ap: props.apId, plan: f.plan, period: f.period, end: f.period === 'date' ? f.end : '', kind: f.kind, offer: f.kind === 'paid' && f.offer })

/** The database works out the dates (and says why not): the screen never does its own sums. */
async function look() {
  const mine = ++asked
  previewError.value = ''; error.value = ''
  if (f.period === 'date' && !f.end) { preview.value = null; return }
  const { data, error: e } = await db.rpc('membership_give', { p: ask(), p_dry: true })
  if (mine !== asked) return          // a newer question is on its way
  if (e) { preview.value = null; previewError.value = e.message; return }
  const d: any = data
  preview.value = d
  // the offer is ticked for the person who may have it, until they untick it
  if (f.kind === 'paid' && d.offer_ok && !offerChosen) { offerChosen = true; if (!f.offer) { f.offer = true; return } }
  if (f.offer && !d.offer_ok) { f.offer = false; return }
  if (!typedAmount.value) f.amount = d.expected != null ? String(Number(d.expected).toFixed(2)) : ''
}
onMounted(async () => {
  const p = await db.from('profiles').select('app_version').eq('id', props.apId).maybeSingle()
  if (p.error) return
  const v = await db.from('version_settings').select('*').eq('version', (p.data as any)?.app_version || 'aim').maybeSingle()
  ver.value = v.data || null
  if (ver.value && f.kind === 'paid' && !ver.value.plans_for_sale.includes(f.plan)) f.plan = ver.value.plans_for_sale[0]
  if (ver.value && !ver.value.yearly_on && f.period === 'year') f.period = 'month'
})
watch(() => [f.plan, f.period, f.end, f.kind, f.offer], () => { typedAmount.value = false; look() })
onMounted(look)

const happens = computed(() => {
  const p = preview.value, name = planLabel(f.plan)
  if (!p) return ''
  if (p.starts_now) return `${name} starts today and runs to ${dayOf(p.to)}.`
  if (p.on_trial) return `The trial continues to ${dayOf(p.from)}. ${f.kind === 'paid' ? 'Paid' : 'Free'} ${name} then runs to ${dayOf(p.to)}, so no trial days are lost.`
  return `The new time is added after the current end: from ${dayOf(p.from)} to ${dayOf(p.to)}.`
})
const canSave = computed(() => !busy.value && !!preview.value && !previewError.value && !(preview.value.needs_admin && !isAdmin.value) && !(f.kind === 'paid' && preview.value.blocked))

async function save() {
  if (!canSave.value) return
  busy.value = true; error.value = ''
  const more = f.kind === 'paid'
    ? { amount: String(f.amount).replace(/[,\s]/g, ''), received_on: f.received_on, method: f.method, reference: f.reference, note: f.note }
    : { reason: f.reason, note: f.note }
  if (f.kind === 'paid' && !/^\d+(\.\d{1,2})?$/.test((more as any).amount)) { error.value = 'Enter the amount received as a number, for example 199.00'; busy.value = false; return }
  const { error: e } = await db.rpc('membership_give', { p: { ...ask(), ...more }, p_dry: false })
  busy.value = false
  if (e) { error.value = e.message; return }
  emit('saved')
}
</script>
