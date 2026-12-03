<template>
  <div v-if="ready" class="refcode">
    <label>Referral code (optional)<input v-model="typed" autocomplete="off" maxlength="12" style="text-transform: uppercase" /></label>
    <div v-if="name" class="okmsg" role="status">Introduced by <b>{{ name }}</b>. Check this is the right person.</div>
    <div v-else-if="typed.trim().length >= 5 && checked === typed" class="err">This code is not known. Check it, or leave it empty.</div>
  </div>
</template>

<script setup lang="ts">
// The referral code on a sign-up form: filled in from the introducer's link, the introducer's name shown before sending.
const model = defineModel<string>({ required: true })       // the code, only when it is a real one
const db = useDb()
const route = useRoute()
const typed = ref(''), name = ref(''), checked = ref(''), ready = ref(false)
let timer: ReturnType<typeof setTimeout> | undefined
async function check() {
  const v = typed.value
  if (v.trim().length < 5) { name.value = ''; model.value = ''; return }
  const { data } = await db.rpc('intro_code_name', { p_code: v })
  if (v !== typed.value) return
  checked.value = v; name.value = (data as any) || ''
  model.value = name.value ? v.trim().toUpperCase() : ''
}
watch(typed, (v) => { name.value = ''; model.value = ''; clearTimeout(timer); timer = setTimeout(check, 300); try { sessionStorage.setItem('ref-code', v) } catch { /* private window */ } })
onMounted(async () => {
  const { error } = await db.rpc('intro_code_name', { p_code: '' })
  if (error) return                                         // the programme is not installed: no field
  ready.value = true
  let saved = ''
  try { saved = sessionStorage.getItem('ref-code') || '' } catch { /* private window */ }
  typed.value = String(route.query.ref || saved).toUpperCase().slice(0, 12)
})
</script>

<style scoped>
.refcode, .refcode label { display: grid; gap: 6px; }
</style>
