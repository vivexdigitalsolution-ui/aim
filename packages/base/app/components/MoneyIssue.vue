<template>
  <div class="missue" aria-label="Issue the invoice">
    <h2 style="margin: 0 0 6px">Issue the invoice</h2>
    <template v-if="plain">
      <p class="muted small">{{ plainText }}</p>
      <button type="button" class="btn omb" :disabled="busy || blocked || (hasAccount && depMissing)" @click="$emit('issue', { p_id: order.id })">Issue the invoice</button>
    </template>
    <template v-else>
      <div class="mgrid">
        <label class="f">Invoice date
          <input v-model="date" type="date" :max="today" :min="minDate" />
          <span class="muted small">Today. Choose an earlier date if it should have been issued then.</span>
        </label>
        <label class="f">Payment term
          <select v-model="key"><option v-if="!key" value="" disabled>Choose a term</option><option v-for="o in options" :key="o.key" :value="o.key">{{ o.label }}</option></select>
          <span class="muted small">{{ (hasAccount || order.dealer_id) && !terms.length ? 'No saved term for this dealer yet. Save one on the dealer\'s page (Dealers, payment terms), or choose here.' : 'The dealer\'s main term is chosen first.' }}</span>
        </label>
        <label class="f">{{ pct >= 100 ? 'Payment due' : 'Deposit due' }}, days after the invoice
          <input v-model.number="depDays" inputmode="numeric" />
          <span class="muted small">{{ fmt(depDue) }}</span>
        </label>
        <label v-if="pct < 100" class="f">Balance due, days before the ETA
          <input v-model.number="balDays" inputmode="numeric" :disabled="!!order.balance_due" />
          <span class="muted small">{{ balText }}</span>
        </label>
      </div>
      <p class="muted small" style="margin: 8px 0 0"><b>{{ summary }}</b></p>
      <div class="omrow" style="margin-top: 10px"><button type="button" class="btn omb" @click="issue" :disabled="busy || !valid || blocked">Issue the invoice</button></div>
      <p v-if="blocked" class="small" style="color: var(--warn); margin: 6px 0 0">The invoice details above have changes that are not saved. Save them first, then issue.</p>
      <p v-if="why" class="small" style="color: var(--warn); margin: 6px 0 0">{{ why }}</p>
    </template>
  </div>
</template>

<script setup lang="ts">
import { OM_DEFAULT_DAYS, omTermOptions } from '../utils/orderMoney'
// The issue panel of a dealer invoice: invoice date, payment term, and the two due dates as days. Before database file 122 it is the old one-button panel.
// The car file's Invoice step can hand over its choices in the address (?term=&dep=&bal=).
const props = defineProps<{ order: any; busy: boolean; blocked?: boolean; depositPct: number | null; settings: { dealer_dep_days: number; balance_before_eta: number } }>()
const emit = defineEmits<{ issue: [args: Record<string, unknown>] }>()
const db = useDb()
const route = useRoute()
const hasAccount = computed(() => !!props.order.ap_id)
const myt = (ms = 0) => new Date(Date.now() + 8 * 3600_000 + ms).toISOString().slice(0, 10)      // the Malaysia date
const today = myt(), minDate = myt(-400 * 86400_000)
const addDays = (iso: string, n: number) => { const d = new Date(iso + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10) }
const fmt = (iso: string) => (iso ? new Date(iso + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }) : '—')

const terms = ref<any[]>([]), plain = ref(false)
const key = ref(''), date = ref(today), depDays = ref<any>(7), balDays = ref<any>(7)
const dep0 = computed(() => props.settings?.dealer_dep_days ?? OM_DEFAULT_DAYS.dep), bal0 = computed(() => props.settings?.balance_before_eta ?? OM_DEFAULT_DAYS.bal)
const startPct = computed(() => (hasAccount.value ? props.depositPct : props.order.dep_agreed) ?? null)
const options = computed(() => omTermOptions(terms.value, dep0.value, bal0.value, startPct.value != null ? Number(startPct.value) : null))
const chosen = computed(() => options.value.find((o) => o.key === key.value) || null)
const pct = computed(() => chosen.value?.pct ?? 0)
const savedTerm = computed(() => terms.value.find((t) => t.id === chosen.value?.termId) || null)

async function loadTerms() {
  if (props.order.dealer_id || hasAccount.value) {
    const r = await db.from('dealer_pay_terms').select('*').eq(props.order.dealer_id ? 'dealer_id' : 'ap_id', props.order.dealer_id || props.order.ap_id).order('is_main', { ascending: false }).order('deposit_pct')
    if (r.error) { plain.value = true; return }      // before file 122
    terms.value = r.data || []
  }
  const q = route.query
  const want = String(q.term || '')
  const first = terms.value.find((t) => t.is_main) || null
  key.value = options.value.find((o) => o.key === want)?.key || (first ? first.id : startPct.value != null ? (options.value.find((o) => o.pct === Number(startPct.value))?.key || '') : '')
  await nextTick()      // the watch on the key has filled the days of the term; then the days handed over win
  pick()
  if (q.dep != null && q.dep !== '') depDays.value = Number(q.dep)
  if (q.bal != null && q.bal !== '') balDays.value = Number(q.bal)
}
// choosing a term fills its days; the days can then be changed for this invoice
function pick() { if (chosen.value) { depDays.value = chosen.value.dep; balDays.value = chosen.value.bal } }
watch(key, pick)

const depDue = computed(() => (date.value && depDays.value !== '' && Number(depDays.value) >= 0 ? addDays(date.value, Number(depDays.value)) : ''))
const balDue = computed(() => {
  if (pct.value >= 100) return ''
  if (props.order.balance_due) return String(props.order.balance_due).slice(0, 10)      // already set on the order
  return props.order.eta && balDays.value !== '' ? addDays(String(props.order.eta).slice(0, 10), -Number(balDays.value)) : ''
})
const balText = computed(() => (props.order.balance_due ? `Already set on the order: ${fmt(balDue.value)}` : props.order.eta ? `${fmt(balDue.value)} (ETA ${fmt(String(props.order.eta).slice(0, 10))})` : 'No ETA yet: the balance date is set when the ETA is known.'))
const why = computed(() => {
  if (!chosen.value) return 'Choose a payment term.'
  if (!(Number(depDays.value) >= 0 && Number(depDays.value) <= 90)) return 'Days after the invoice are between 0 and 90.'
  if (pct.value < 100 && !props.order.balance_due && !(Number(balDays.value) >= 0 && Number(balDays.value) <= 90)) return 'Days before the ETA are between 0 and 90.'
  if (pct.value < 100 && balDue.value && depDue.value && balDue.value < depDue.value) return 'The balance would be due before the deposit: use fewer days after the invoice or fewer days before the ETA.'
  return ''
})
const valid = computed(() => !!chosen.value && !why.value && !!date.value && date.value <= today && !!depDue.value)
const summary = computed(() => (pct.value >= 100
  ? `100% one-time payment due ${fmt(depDue.value)}.`
  : `${pct.value}% deposit due ${fmt(depDue.value)}${balDue.value ? `, ${100 - pct.value}% balance due ${fmt(balDue.value)}` : ', balance date when the ETA is known'}.`) + (date.value < today ? ` Invoice dated ${fmt(date.value)}.` : ''))
const plainText = computed(() => (props.depositPct == null ? 'Set this dealer\'s deposit % first (on the right).' : `The invoice asks ${props.depositPct}% deposit, due ${props.settings.dealer_dep_days} days after today.`))
const depMissing = computed(() => props.depositPct == null)

function issue() {
  const t = savedTerm.value
  emit('issue', {
    p_id: props.order.id, p_term: t ? t.id : null, p_date: date.value,
    p_pct: !t || pct.value !== Number(t.deposit_pct) ? pct.value : null,
    p_deposit_due: depDue.value, p_balance_due: pct.value >= 100 ? null : balDue.value || null,
  })
}
onMounted(loadTerms)
</script>

<style scoped>
.mgrid { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; }
</style>
