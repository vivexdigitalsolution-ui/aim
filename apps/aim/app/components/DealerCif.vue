<template>
  <!-- staff only: the CIF rates table is the guideline, one amount is confirmed for each dealer (database update 94) -->
  <div v-if="ready" class="dcif" aria-label="CIF for this dealer">
    <h2 style="font-size: 14px">CIF for this dealer</h2>
    <div class="small muted">CIF guideline (the team’s CIF rates table):</div>
    <div v-for="(r, i) in guide" :key="i" class="small band"><span>{{ band(r) }}</span><b>{{ r.mode === 'percent' ? Number(r.value) + '% of the car price' : yen(r.value) }}</b></div>
    <div class="small" :style="confirmed == null ? 'color: var(--warn)' : ''">{{ confirmed == null ? 'No CIF confirmed for this dealer yet.' : `Confirmed: ${yen(confirmed)} on ${day(at)}` }}</div>
    <div class="row wrap" style="gap: 8px; justify-content: flex-start; align-items: flex-end">
      <label class="f" style="margin: 0">CIF for this dealer (¥)<NumInput v-model="value" /></label>
      <button type="button" class="btn sm" :disabled="busy || value == null || value === confirmed" @click="save">Confirm this CIF</button>
    </div>
    <div class="small muted">It goes on their new bid orders and their waiting ones that had no other amount. Where the table charges a percentage, the table is used.</div>
    <div v-if="msg" class="okmsg">{{ msg }}</div>
    <div v-if="err" class="err">{{ err }}</div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ apId: string }>()
const db = useDb()
const guide = ref<any[]>([]), confirmed = ref<number | null>(null), at = ref(''), value = ref<number | null>(null)
const ready = ref(false), busy = ref(false), msg = ref(''), err = ref('')
const yen = (v: unknown) => '¥' + Math.round(Number(v)).toLocaleString('en-US')
const day = (iso: string) => (iso ? new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' }) : '')
const band = (r: any) => (r.to_jpy == null ? `${yen(r.from_jpy)} and above` : `${yen(r.from_jpy)} to under ${yen(r.to_jpy)}`)

async function load() {
  const id = props.apId
  const [g, c] = await Promise.all([db.from('cif_rates').select('from_jpy,to_jpy,mode,value,active').order('from_jpy'), db.from('dealer_cif').select('cif_jpy,confirmed_at').eq('ap_id', id).maybeSingle()])
  if (id !== props.apId) return
  if (c.error) { ready.value = false; return }      // before database update 94
  guide.value = ((g.data || []) as any[]).filter((r) => r.active !== false)
  confirmed.value = c.data ? Number((c.data as any).cif_jpy) : null
  at.value = (c.data as any)?.confirmed_at || ''
  value.value = confirmed.value
  ready.value = true
}
async function save() {
  busy.value = true; msg.value = ''; err.value = ''
  const { error } = await db.rpc('dealer_cif_set', { p_ap: props.apId, p_cif: value.value })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(); msg.value = 'Confirmed'
}
watch(() => props.apId, () => { ready.value = false; msg.value = ''; err.value = ''; load() }, { immediate: true })
</script>

<style scoped>
.dcif { display: grid; gap: 8px; border: 1px solid var(--line); border-radius: 10px; padding: 12px; }
.band { display: flex; justify-content: space-between; gap: 12px; border-bottom: 1px solid var(--line); padding: 3px 0; }
.band b { text-align: right; }
</style>
