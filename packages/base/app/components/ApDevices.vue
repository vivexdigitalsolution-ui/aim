<template>
  <div v-if="ready" class="devices">
    <h2>Devices</h2>
    <p class="small muted">One device at a time. Moving to another needs an emailed code. A device above the limit of {{ max }} suspends the account.</p>
    <div v-for="d in devices" :key="d.device_id" class="dev small">
      <span><b>{{ d.label || 'Unknown device' }}</b><br /><span class="muted">first {{ fmtMytDateTime(d.first_seen_at) }} · last used {{ fmtMytDateTime(d.last_seen_at) }}</span></span>
      <span v-if="d.device_id === current" class="chip ok">in use</span>
    </div>
    <div v-if="!devices.length" class="muted small">None yet.</div>
    <div v-else class="small muted">{{ devices.length }} of {{ max }} used · changed device {{ switches }} time{{ switches === 1 ? '' : 's' }} in the last 30 days</div>
    <div v-if="err" class="err">{{ err }}</div>
    <div v-if="devices.length"><button class="btn ghost sm" :disabled="busy" @click="reset">Reset devices</button></div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

// staff only, on a dealer's card. Shows nothing before database update 72.
const props = defineProps<{ apId: string; status: string }>()
const db = useDb()
const ready = ref(false), busy = ref(false), err = ref('')
const devices = ref<any[]>([]), current = ref(''), max = ref(5), switches = ref(0)

async function load() {
  err.value = ''
  const since = new Date(Date.now() - 30 * 86400_000).toISOString()
  const [d, s, a, e] = await Promise.all([
    db.from('ap_devices').select('device_id,label,first_seen_at,last_seen_at').eq('user_id', props.apId).is('cleared_at', null).order('last_seen_at', { ascending: false }),
    db.from('ap_sessions').select('device_id').eq('user_id', props.apId).maybeSingle(),
    db.from('app_settings').select('*').maybeSingle(),
    db.from('ap_device_events').select('id', { count: 'exact', head: true }).eq('user_id', props.apId).eq('event', 'switched').gt('at', since),
  ])
  if (d.error) { ready.value = false; return }
  devices.value = d.data || []; current.value = (s.data as any)?.device_id || ''; max.value = (a.data as any)?.max_devices ?? 5; switches.value = e.count || 0
  ready.value = true
}
async function reset() {
  if (!await askYes('Forget this dealer\'s devices? They are signed out, and the next device they use is the first again.', { title: 'Forget devices', ok: 'Forget devices', danger: true })) return
  busy.value = true; err.value = ''
  const { error } = await db.rpc('reset_ap_devices', { p_ap: props.apId })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load()
}
watch(() => [props.apId, props.status], load, { immediate: true })
</script>

<style scoped>
.devices { display: grid; gap: 8px; }
.devices h2 { font-size: 14px; margin: 0; }
.devices p { margin: 0; }
.dev { display: flex; justify-content: space-between; align-items: center; gap: 8px; border-top: 1px solid var(--line); padding-top: 6px; }
.dev > span:first-child { min-width: 0; overflow-wrap: anywhere; }
</style>
