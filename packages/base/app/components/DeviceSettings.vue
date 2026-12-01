<template>
  <div v-if="ready" class="card col" style="margin-top: 14px">
    <h2>One device at a time</h2>
    <p class="small muted" style="margin: 0">Dealer accounts only. A device above the limit suspends the account until staff reactivate it.</p>
    <div class="fields">
      <label class="f">Different devices allowed<input v-model.number="max" type="number" min="1" max="50" :disabled="!isAdmin" /></label>
      <label class="f">Support contact shown to a suspended dealer<input v-model="support" placeholder="WhatsApp number or email" :disabled="!isAdmin" /></label>
    </div>
    <div v-if="msg" class="okmsg">{{ msg }}</div>
    <div v-if="err" class="err">{{ err }}</div>
    <div v-if="isAdmin"><button class="btn" :disabled="busy" @click="save">Save device rules</button></div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin } = useAuth()
const ready = ref(false), busy = ref(false), msg = ref(''), err = ref('')
const max = ref(5), support = ref('')

onMounted(async () => {
  const { data } = await db.from('app_settings').select('*').maybeSingle()
  if (!data || (data as any).max_devices === undefined) return      // before database update 72
  max.value = (data as any).max_devices; support.value = (data as any).support_contact || ''
  ready.value = true
})
async function save() {
  busy.value = true; msg.value = ''; err.value = ''
  const { error } = await db.from('app_settings').update({ max_devices: Math.min(50, Math.max(1, Math.round(Number(max.value)) || 5)), support_contact: support.value.trim() || null, updated_at: new Date().toISOString() }).eq('id', true)
  busy.value = false
  if (error) { err.value = error.message; return }
  msg.value = 'Device rules saved.'
}
</script>

<style scoped>
.fields { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; }
.fields .f { display: grid; gap: 5px; font-size: 12px; color: var(--mu); }
.fields input { width: 100%; box-sizing: border-box; }
</style>
