<template>
  <form class="apinv" aria-label="Invoice details of this dealer" @submit.prevent="save">
    <h2>Printed on their invoices</h2>
    <p v-if="!ready" class="muted small">Run supabase/migrations/82_japan_invoice.sql to fill these in.</p>
    <template v-else>
      <label class="f">Company name<input v-model="f.company_name" /></label>
      <label class="f">Address<textarea v-model="f.address" rows="3" placeholder="Street, area, postcode, city, country" /></label>
      <div class="apinvtwo">
        <label class="f">Company registration no.<input v-model="f.company_reg_no" placeholder="e.g. 1234567-A" /></label>
        <label class="f">Attention (contact person)<input v-model="f.contact_name" /></label>
        <label class="f">Telephone<input v-model="f.phone" inputmode="tel" /></label>
        <label class="f">Email (their sign-in email)<input :value="ap.email" disabled /></label>
      </div>
      <div class="muted small">An invoice already issued keeps what it was issued with, until an admin saves its invoice details again.</div>
      <div v-if="msg" :class="bad ? 'err' : 'okmsg'" role="status">{{ msg }}</div>
      <div><button class="btn" :disabled="busy">Save invoice details</button></div>
    </template>
  </form>
</template>

<script setup lang="ts">
const props = defineProps<{ ap: any }>()
const emit = defineEmits<{ saved: [] }>()
const db = useDb()
const KEYS = ['company_name', 'address', 'company_reg_no', 'contact_name', 'phone'] as const
const f = reactive<Record<string, string>>({}), busy = ref(false), msg = ref(''), bad = ref(false)
const ready = computed(() => 'company_reg_no' in props.ap)
watch(() => props.ap.id, () => { for (const k of KEYS) f[k] = props.ap[k] || ''; msg.value = '' }, { immediate: true })
async function save() {
  busy.value = true; msg.value = ''
  const { error } = await db.from('profiles').update(Object.fromEntries(KEYS.map((k) => [k, f[k]!.trim() || null]))).eq('id', props.ap.id)
  busy.value = false; bad.value = !!error
  msg.value = error ? error.message : 'Saved'
  if (!error) { for (const k of KEYS) props.ap[k] = f[k]!.trim() || null; emit('saved') }
}
</script>

<style scoped>
.apinv { border-top: 1px solid var(--line); padding-top: 12px; display: grid; gap: 10px; }
.apinv h2 { font-size: 14px; margin: 0; }
.apinv .f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .apinv input, .apinv textarea { width: 100%; min-width: 0; }
.apinvtwo { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.apinv textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
@media (max-width: 640px) { .apinvtwo { grid-template-columns: 1fr; } .apinv input, .apinv textarea { font-size: 16px; } }
</style>
