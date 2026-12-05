<template>
  <div class="hubauth">
    <form class="card box" novalidate @submit.prevent="submit">
      <div class="brand" style="padding: 0"><div class="logo">HUB</div><div><b>PAW-J Hub</b><small>Staff only</small></div></div>
      <h1>Sign in</h1>
      <div v-if="route.query.staff" class="err" role="alert">That account is not a staff account. Dealers use the AIM site.</div>
      <label class="f">Work email<input v-model="email" type="email" autocomplete="email" /></label>
      <label class="f">Password<input v-model="password" type="password" autocomplete="current-password" /></label>
      <div v-if="error" class="err" role="alert">{{ error }}</div>
      <div v-if="info" class="okmsg" role="status">{{ info }}</div>
      <button type="submit" class="btn" :disabled="busy">{{ busy ? 'Signing in ...' : 'Sign in' }}</button>
      <button type="button" class="btn ghost" @click="forgot">Forgot password?</button>
    </form>
  </div>
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
const { signIn, signOut, resetPassword, isStaff, isJapan } = useAuth()
const route = useRoute()
const email = ref(''), password = ref(''), busy = ref(false), error = ref(''), info = ref('')
async function forgot() {
  error.value = ''; info.value = ''
  if (!email.value.trim()) { error.value = 'Type your email above first, then press “Forgot password?”'; return }
  try { await resetPassword(email.value.trim()); info.value = 'If that email has an account, we sent a link to choose a new password.' } catch (e: any) { error.value = e.message }
}
async function submit() {
  error.value = ''; info.value = ''
  if (!email.value || !password.value) { error.value = 'Enter your email and password'; return }
  busy.value = true
  try {
    await signIn(email.value.trim(), password.value)
    if (!isStaff.value && !isJapan.value) { await signOut(); error.value = 'That account is not a staff account. Dealers use the AIM site.'; return }
    const next = String(route.query.next || ''); await navigateTo(next.startsWith('/') && !next.startsWith('//') ? next : '/')
  } catch (e: any) { error.value = e.message || 'Something went wrong' } finally { busy.value = false }
}
</script>

<style scoped>
.hubauth { min-height: 100%; display: grid; place-items: center; padding: 16px; }
.box { width: 360px; max-width: 100%; display: grid; gap: 12px; padding: 22px; }
.box label { display: grid; gap: 6px; }
.box input, .box .btn { width: 100%; height: 44px; }
</style>
