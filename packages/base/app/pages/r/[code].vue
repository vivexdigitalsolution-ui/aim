<template>
  <div class="om ompublic">
    <div class="ombrand">Public Auto World</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <p v-else-if="!name" class="card">This link is not valid any more. Please contact us directly.</p>
    <template v-else>
      <h1>Looking for a car from Japan?</h1>
      <p class="card">Introduced by <b>{{ name }}</b>. They may receive a commission from us. It does not change your price.</p>
      <p v-if="sent" class="okmsg" role="status">Thank you. Our team will contact you and ask you to confirm who introduced you.</p>
      <form v-else class="card" aria-label="Contact form" novalidate @submit.prevent="send">
        <div class="omgrid">
          <label class="f">Your name<input v-model="f.name" autocomplete="name" maxlength="120" /></label>
          <label class="f">Phone (WhatsApp)<input v-model="f.phone" type="tel" autocomplete="tel" placeholder="+60" maxlength="30" /></label>
          <label class="f omwide">What car are you looking for?<input v-model="f.wants" maxlength="300" /></label>
        </div>
        <label class="omrow small omtick"><input v-model="f.consent" type="checkbox" /> I agree that the company may contact me and keep these details.</label>
        <div v-if="err" class="err" style="margin: 8px 0">{{ err }}</div>
        <button class="btn omb" :disabled="busy">{{ busy ? 'Sending ...' : 'Send' }}</button>
      </form>
      <p class="muted small">No account needed. Never pay an introducer: all payments go to the company's own bank account.</p>
      <p class="small">A car dealer? <NuxtLink :to="dealerLink" class="ac">Create a dealer account with code {{ code }}</NuxtLink></p>
    </template>
  </div>
</template>

<script setup lang="ts">
// A walk-in buyer's page: open without signing in.
definePageMeta({ layout: false })
const db = useDb()
const route = useRoute(), router = useRouter()
const code = String(route.params.code).toUpperCase()
const name = ref(''), loading = ref(true), sent = ref(false), busy = ref(false), err = ref('')
const f = reactive({ name: '', phone: '', wants: '', consent: false })
const dealerLink = computed(() => (router.resolve('/register').matched.length ? `/register?ref=${code}` : `/login?register=1&ref=${code}`))
async function send() {
  err.value = ''
  if (!f.name.trim() || f.phone.replace(/\D/g, '').length < 9) { err.value = 'Enter your name and phone number'; return }
  if (!f.consent) { err.value = 'Tick the box so we may contact you'; return }
  busy.value = true
  const { error } = await db.rpc('referral_lead', { p_code: code, p: { ...f } })
  busy.value = false
  if (error) { err.value = error.message; return }
  sent.value = true
}
onMounted(async () => {
  const { data } = await db.rpc('intro_code_name', { p_code: code })
  name.value = (data as any) || ''; loading.value = false
})
</script>
