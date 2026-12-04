<template>
  <div class="card" aria-label="Commission">
    <h2>Commission on this car</h2>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <p v-if="notReady" class="muted small">To work out commission, run supabase/migrations/83_commission.sql in the Supabase SQL Editor.</p>
    <template v-else-if="d">
      <p class="muted small">Only admins see this. Company roles are earned when: <b>{{ pointText }}</b>. Sales and referral: delivered and paid in full.</p>
      <label v-if="d.kind === 'customer'" class="f omdisc">Discount given<OmNum v-model="discount" pre="RM" min="0" step="0.01" :disabled="closed" /><span class="muted small">Sales 1% is on the body price after this discount ({{ commRM(Math.max(Number(d.body_price || 0) - Number(discount || 0), 0)) }}).</span></label>
      <div v-for="l in d.lines" :key="l.id" class="cml" :aria-label="l.role_name">
        <div class="cmtop">
          <span><b>{{ l.role_name }}</b> <span class="chip" :class="commState[l.state]?.cls">{{ commState[l.state]?.label }}</span></span>
          <b>{{ commRM(edit[l.id] && edit[l.id]!.override !== '' ? edit[l.id]!.override : l.amount) }}</b>
        </div>
        <div v-if="l.kind === 'referral'" class="muted small">{{ l.person || 'No introducer' }}<template v-if="l.note && l.note !== 'no introducer'"> · {{ l.note }}</template></div>
        <div v-else-if="edit[l.id]" class="cmrow">
          <select v-model="edit[l.id]!.person_id" :aria-label="'Who gets ' + l.role_name" :disabled="locked(l)">
            <option value="">choose who</option><option v-for="p in people(l)" :key="p.id" :value="p.id">{{ p.name }}</option>
          </select>
          <label v-if="l.tick_label" class="omrow small"><input v-model="edit[l.id]!.tick" type="checkbox" :disabled="locked(l)" /> {{ l.tick_label }} ({{ commRM(l.tick_amount) }})</label>
          <span v-if="l.calc === 'percent'" class="muted small">{{ l.base }}% of the price after discount</span>
        </div>
        <div v-if="l.kind === 'referral' && !locked(l)" class="cmrow">
          <template v-if="ref_">
            <select v-model="ref_.id" aria-label="Introduced buyer"><option value="">no introducer</option><option v-for="b in ref_.list" :key="b.id" :value="b.id">{{ b.name }} (through {{ b.introducer }})</option></select>
            <input v-model="ref_.reason" aria-label="Reason for the introducer" placeholder="Why it is changed" />
            <button type="button" class="btn omb" :disabled="busy || !ref_.reason.trim()" @click="setReferral">Set</button>
          </template>
          <button v-else type="button" class="btn ghost sm omb" @click="pickReferral">Correct the introducer</button>
        </div>
        <div v-if="edit[l.id] && !locked(l) && !(l.kind === 'referral' && l.state === 'none')" class="cmrow">
          <template v-if="edit[l.id]!.change">
            <OmNum v-model="edit[l.id]!.override" pre="RM" min="0" step="0.01" :aria-label="'Other amount for ' + l.role_name" placeholder="usual" />
            <input v-model="edit[l.id]!.reason" :aria-label="'Reason for ' + l.role_name" placeholder="Why the amount is changed" />
          </template>
          <button v-else type="button" class="btn ghost sm omb" @click="edit[l.id]!.change = true">Change the amount</button>
        </div>
        <div v-if="l.override_reason" class="muted small">Amount changed: {{ l.override_reason }}</div>
        <div v-if="l.approved_name" class="muted small">Approved by {{ l.approved_name }}<b v-if="l.approved_self" class="ombad"> (their own commission)</b><template v-if="l.paid_on"> · paid {{ omDay(l.paid_on) }}, ref {{ l.bank_ref }}</template></div>
      </div>
      <div class="omkv total"><span>Total on this car</span><b>{{ commRM(total) }}</b></div>
      <div v-if="d.status === 'cancelled' || d.status === 'resold'" class="muted small">This order is cancelled: it earns no commission.</div>
      <div v-else class="omrow">
        <button type="button" class="btn omb" :disabled="busy || !changed" @click="save">Save commission</button>
        <button type="button" class="btn ghost omb" :disabled="busy" @click="refresh">Use today's roles and amounts</button>
        <NuxtLink to="/commission" class="ac small">All commission</NuxtLink>
      </div>
      <div v-if="msg" class="okmsg" role="status" style="margin-top: 8px">{{ msg }}</div>
    </template>
  </div>
</template>

<script setup lang="ts">
// One order's commission: who gets each role, the ticks, the discount, a changed amount. Admin only (the database enforces it).
const props = defineProps<{ orderId: string; stamp?: string }>()
const db = useDb()
const d = ref<any>(null), err = ref(''), msg = ref(''), busy = ref(false), notReady = ref(false)
const discount = ref<any>(''), edit = reactive<Record<string, { person_id: string; tick: boolean; override: any; reason: string; change: boolean }>>({})
const closed = computed(() => d.value?.status === 'cancelled' || d.value?.status === 'resold')
const locked = (l: any) => closed.value || !!l.approved_name
const pointText = computed(() => (commPoints.find((p) => p[0] === d.value?.points?.company)?.[1] || '').replace(/^./, (x) => x.toLowerCase()))
const ref_ = ref<{ id: string; reason: string; list: any[] } | null>(null)
async function pickReferral() {
  err.value = ''
  const { data, error } = await db.rpc('intro_admin')
  if (error) { err.value = commMissing(error) ? 'Run supabase/migrations/84_introducers.sql first.' : error.message; return }
  ref_.value = { id: '', reason: '', list: ((data as any).buyers || []).filter((b: any) => b.status === 'confirmed') }
}
async function setReferral() {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc('referral_set_order', { p_order: props.orderId, p_referral: ref_.value!.id || null, p_reason: ref_.value!.reason })
  busy.value = false
  if (error) { err.value = error.message; return }
  ref_.value = null; msg.value = 'Introducer saved'; await load()
}
// the people listed for the role in Commission setup (everybody when none are listed), plus whoever is on the line now
const people = (l: any) => {
  const list = l.choices?.length ? d.value.people.filter((p: any) => l.choices.includes(p.id)) : d.value.people
  return l.person_id && !list.some((p: any) => p.id === l.person_id) ? [{ id: l.person_id, name: l.person }, ...list] : list
}
const total = computed(() => (d.value?.lines || []).reduce((t: number, l: any) => t + (['none', 'cancelled'].includes(l.state) ? 0 : Number(l.amount)), 0))
const str = (v: unknown) => (v === null || v === undefined ? '' : String(v))
const changes = computed(() => (d.value?.lines || []).flatMap((l: any) => {
  const e = edit[l.id]; if (!e || locked(l)) return []
  const x: Record<string, any> = {}
  if (e.person_id !== str(l.person_id) && l.kind !== 'referral') x.person_id = e.person_id
  if (e.tick !== l.tick) x.tick = e.tick
  if (str(e.override) !== str(l.override) || (e.change && e.reason !== str(l.override_reason))) { x.override = str(e.override); x.override_reason = e.reason }
  return Object.keys(x).length ? [{ id: l.id, ...x }] : []
}))
const discountChanged = computed(() => d.value?.kind === 'customer' && str(discount.value) !== str(d.value.discount))
const changed = computed(() => changes.value.length > 0 || discountChanged.value)

async function load() {
  const { data, error } = await db.rpc('comm_order_get', { p_order: props.orderId })
  if (error) { if (commMissing(error)) notReady.value = true; else err.value = error.message; return }
  if (!data) return
  d.value = data
  discount.value = d.value.discount ?? ''
  for (const k of Object.keys(edit)) delete edit[k]
  for (const l of d.value.lines) edit[l.id] = { person_id: str(l.person_id), tick: !!l.tick, override: str(l.override), reason: str(l.override_reason), change: l.override != null }
}
async function send(p: Record<string, unknown>, done: string) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc('comm_order_save', { p_order: props.orderId, p })
  busy.value = false
  if (error) { err.value = error.message; return }
  msg.value = done; await load()
}
const save = () => send({ lines: changes.value, ...(discountChanged.value ? { discount: str(discount.value) } : {}) }, 'Commission saved')
const refresh = async () => { if (await askYes('Replace the lines that are not approved yet with today\'s roles and amounts?', { title: 'Update commission lines', ok: 'Replace' })) await send({ refresh: true }, 'Updated') }
watch(() => props.stamp, load)
onMounted(load)
</script>
