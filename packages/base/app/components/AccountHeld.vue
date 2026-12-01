<template>
  <template v-if="forDevices">
    <h1>Account suspended</h1>
    <p>Your account was used on more than {{ info.max }} different devices, so we have suspended it. This protects accounts from being shared.</p>
    <p><b>Please contact our support team and tell them why you changed device so many times.</b> They will check and reactivate your account.</p>
    <p v-if="info.support">Support: <b class="contact">{{ info.support }}</b></p>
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
const { profile } = useAuth()
const { info } = useDeviceLock()
const forDevices = computed(() => profile.value?.status === 'suspended' && /^Too many devices/.test(profile.value.suspended_reason || ''))
</script>

<style scoped>
p { margin: 0 0 8px; }
.contact { overflow-wrap: anywhere; }
</style>
