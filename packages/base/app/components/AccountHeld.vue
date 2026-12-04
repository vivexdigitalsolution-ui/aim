<template>
  <template v-if="forDevices">
    <h1>Account suspended</h1>
    <p>Your account was used on more than {{ info.max }} different devices, so we have suspended it. This protects accounts from being shared.</p>
    <p><b>Please contact our support team and tell them why you changed device so many times.</b> They will check and reactivate your account.</p>
    <p v-if="info.support">Support: <b class="contact">{{ info.support }}</b></p>
  </template>
  <template v-else-if="held">
    <h1>Your account is suspended</h1>
    <p><b>{{ profile?.suspended_reason }}.</b></p>
    <p>Your orders, payments and invoices are kept. Money still owed stays due.</p>
    <a v-if="wa" :href="wa" target="_blank" rel="noopener" class="btn hbtn">Contact us on WhatsApp</a>
    <NuxtLink to="/payments" class="btn ghost hbtn">My payments and invoices</NuxtLink>
  </template>
  <template v-else-if="profile?.status === 'suspended'">
    <h1>Account suspended</h1>
    <p>Your account is suspended. Please contact our support team.</p>
  </template>
  <template v-else>
    <h1>Waiting for approval</h1>
    <p class="muted">Your account is not active yet. We will activate it after checking your details.</p>
  </template>
</template>

<script setup lang="ts">
const { profile, user } = useAuth()
const { load, whatsapp } = useMembership()
const held = computed(() => heldDealer(profile.value))
const wa = computed(() => (whatsapp.value ? `https://wa.me/${whatsapp.value}?text=${encodeURIComponent(`Hi, my account is suspended. ${profile.value?.company_name || ''} ${user.value?.email || ''}`.trim())}` : ''))
onMounted(() => { if (held.value) load(true) })
const { info } = useDeviceLock()
const forDevices = computed(() => profile.value?.status === 'suspended' && /^Too many devices/.test(profile.value.suspended_reason || ''))
</script>

<style scoped>
p { margin: 0 0 8px; }
.contact { overflow-wrap: anywhere; }
.hbtn { display: flex; align-items: center; justify-content: center; text-decoration: none; min-height: 40px; margin-bottom: 8px; }
</style>
