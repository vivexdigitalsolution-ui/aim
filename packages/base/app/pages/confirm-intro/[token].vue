<template>
  <div class="om ompublic">
    <div class="ombrand">Public Auto World</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <p v-else-if="!d" class="card">This link is not valid.</p>
    <template v-else>
      <h1>Who introduced you?</h1>
      <div v-if="d.status === 'lead' && !done" class="card" aria-label="Confirm">
        <div class="muted small">Your details</div><p><b>{{ d.name }}</b>, {{ d.phone }}</p>
        <div class="muted small">Introducer</div><p style="font-size: 22px"><b>{{ d.introducer }}</b></p>
        <p class="small">They may receive a commission from us. It does not change your price. The introducer counts only after you press yes.</p>
        <div v-if="err" class="err" style="margin-bottom: 8px">{{ err }}</div>
        <div class="omrow"><button type="button" class="btn omb" :disabled="busy" @click="answer(true)">Yes, that is right</button><button type="button" class="btn ghost omb" :disabled="busy" @click="answer(false)">No, nobody introduced me</button></div>
      </div>
      <p v-else class="card" role="status">{{ result }}</p>
    </template>
  </div>
</template>

<script setup lang="ts">
// The one-time link staff send a walk-in buyer: open without signing in.
definePageMeta({ layout: false })
const db = useDb()
const token = String(useRoute().params.token)
const d = ref<any>(null), loading = ref(true), busy = ref(false), err = ref(''), done = ref('')
const result = computed(() => done.value === 'confirmed' ? 'Thank you. Your introducer is recorded.' : done.value === 'rejected' ? 'Thank you. No introducer is recorded.' : done.value === 'existing' ? 'Thank you. You are already with us, so no introducer is recorded.' : 'This link has been used already. Thank you.')
async function answer(yes: boolean) {
  busy.value = true; err.value = ''
  const { data, error } = await db.rpc('referral_confirm', { p_token: token, p_yes: yes })
  busy.value = false
  if (error) { err.value = error.message; return }
  done.value = String(data)
}
onMounted(async () => {
  const { data } = await db.rpc('referral_confirm_info', { p_token: token })
  d.value = data || null; loading.value = false
})
</script>
