<template>
  <template v-if="d">
    <div class="card mform" style="margin-top: 14px" aria-label="Version">
      <h2>Version</h2>
      <div>This dealer uses <b>{{ NAMES[d.app_version] }}</b>. The layout and rules follow this choice. Time already paid stays.</div>
      <div v-if="isAdmin" class="mseg" role="group" aria-label="Version">
        <button v-for="(label, k) in NAMES" :key="k" type="button" :class="{ on: d.app_version === k }" :aria-pressed="d.app_version === k" :disabled="busy" @click="setVersion(k)">{{ label }}</button>
      </div>
      <div v-else class="muted small">Only an admin can change it.</div>
    </div>

    <div v-if="r && !r.first" class="card mform" style="margin-top: 14px" aria-label="Renewal check">
      <h2>Renewal check</h2>
      <template v-if="r.needs_car">
        <div class="line"><span>Current period</span><span>{{ dayOf(r.period_from) }} to {{ dayOf(r.period_to) }}</span></div>
        <div class="line"><span>Cars bought in it</span><b :class="{ down: !r.met }">{{ r.cars }} of {{ r.cars_needed }}</b></div>
        <div class="line"><span>Renewal</span><span>{{ r.can_renew ? (r.met ? 'Open' : 'One renewal allowed by an admin') : 'Cannot renew yet' }}</span></div>
        <div v-if="!r.can_renew && ahead" class="line"><span>On {{ dayOf(r.period_to) }}</span><span>{{ r.no_car_action === 'suspend' ? 'Account will be suspended' : 'Moves to Free' }}</span></div>
        <p class="muted small">A won bid counts, unless its order was cancelled. A bid that is only placed does not.</p>
      </template>
      <div v-else class="muted">No car is needed to renew this dealer.</div>
    </div>

    <div v-if="isAdmin && (d.status === 'suspended' || (r && !r.can_renew))" class="card mform" style="margin-top: 14px" aria-label="Admin override">
      <h2>Admin override</h2>
      <div v-if="d.status === 'suspended'" class="mwarn">Suspended: {{ d.suspended_reason || 'no reason written' }}</div>
      <label>Reason (kept in the history)<input v-model="reason" maxlength="200" /></label>
      <div class="row wrap" style="gap: 8px; justify-content: flex-start">
        <button v-if="r && !r.can_renew" type="button" class="btn" :disabled="busy || !reason.trim()" @click="act('membership_allow_renewal', 'One renewal allowed.')">Allow one renewal</button>
        <button v-if="d.status === 'suspended'" type="button" class="btn ghost" :disabled="busy || !reason.trim()" @click="act('membership_reactivate', 'Account reactivated.')">Reactivate suspended account</button>
      </div>
      <p class="muted small">Reactivating alone does not open renewal. Allow one renewal as well if this dealer may pay again without a car.</p>
    </div>
    <div v-if="err" class="err" role="alert" style="margin-top: 10px">{{ err }}</div>
  </template>
</template>

<script setup lang="ts">
const props = defineProps<{ apId: string }>()
const emit = defineEmits<{ changed: [message: string] }>()
const db = useDb()
const { isAdmin } = useAuth()
const NAMES: Record<string, string> = { aim: 'AIM', partner: 'Partner' }
const d = ref<any>(null), r = ref<any>(null), reason = ref(''), busy = ref(false), err = ref('')
const ahead = computed(() => !!r.value?.period_to && new Date(r.value.period_to).getTime() > Date.now())

/** Before database update 88 there is no version: the card stays away. */
async function load() {
  const [p, all] = await Promise.all([
    db.from('profiles').select('app_version,status,suspended_reason').eq('id', props.apId).maybeSingle(),
    db.rpc('membership_renewals'),
  ])
  d.value = p.error ? null : p.data
  r.value = all.error ? null : (all.data as any)?.[props.apId] || null
}
async function run(fn: string, args: Record<string, unknown>, message: string) {
  busy.value = true; err.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  if (error) { err.value = error.message; return }
  reason.value = ''; await load(); emit('changed', message)
}
const act = (fn: string, message: string) => run(fn, { p_ap: props.apId, p_reason: reason.value.trim() }, message)
async function setVersion(v: string) {
  if (v === d.value.app_version || !(await askYes(`Change this dealer to ${NAMES[v]}? Its rules apply from now on.`, { title: 'Change version', ok: `Change to ${NAMES[v]}` }))) return
  await run('membership_set_version', { p_ap: props.apId, p_version: v, p_reason: null }, `Version changed to ${NAMES[v]}.`)
}
onMounted(load)
</script>

<style scoped>
.line { display: flex; justify-content: space-between; gap: 14px; border-top: 1px solid var(--line); padding-top: 8px; font-size: 14px; }
.line span:first-child { color: var(--mu); }
.line > :last-child { text-align: right; }
</style>
