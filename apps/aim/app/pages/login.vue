<template>
  <AuthShell kind="signin">
    <nav class="atabs" aria-label="Sign in or register"><NuxtLink to="/login" class="on" aria-current="page">Sign in</NuxtLink><NuxtLink to="/register">New dealer</NuxtLink></nav>
    <form class="aform" novalidate @submit.prevent="submit">
      <div><h1>Welcome back</h1><p class="intro">{{ isPartner ? 'Sign in to see the cars and place bid orders.' : 'Sign in to your AIM account.' }}</p></div>
      <div v-if="route.query.staff" class="err" role="alert">That is a staff account. Staff sign in at <a href="https://hub.paw-j.com">hub.paw-j.com</a>.</div>
      <div v-if="route.query.ended" class="okmsg">Your viewing time has ended. Thank you for visiting: ask us in the shop if you want to look again.</div>
      <label class="afield">Email<input v-model="email" type="email" autocomplete="email" placeholder="you@company.com" /></label>
      <div class="afield">
        <div class="arow"><label for="pw">Password</label><button type="button" class="alink" @click="forgot">Forgot password?</button></div>
        <div class="apw"><input id="pw" v-model="password" :type="show ? 'text' : 'password'" autocomplete="current-password" placeholder="Your password" /><button type="button" :aria-pressed="show" @click="show = !show">{{ show ? 'Hide' : 'Show' }}</button></div>
      </div>
      <div v-if="error" class="err" role="alert">{{ error }}</div>
      <div v-if="info" class="okmsg" role="status">{{ info }}</div>
      <button type="submit" class="abtn" :disabled="busy">Sign in</button>
      <p class="acentre">New dealer? <NuxtLink to="/register" class="alink">Create an account</NuxtLink></p>
      <p class="anote">One account works on one device at a time. Moving to another device needs a code sent to your email.</p>
    </form>
  </AuthShell>
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
const { signIn, resetPassword, profile } = useAuth()
const { isPartner } = useLook()
const route = useRoute()
const email = ref(''), password = ref(''), show = ref(false), busy = ref(false), error = ref(''), info = ref('')
async function forgot() {
  error.value = ''; info.value = ''
  if (!email.value.trim()) { error.value = 'Type your email above first, then press “Forgot password?”'; return }
  try { await resetPassword(email.value.trim()); info.value = 'If that email has an account, we sent a link to choose a new password. Check your inbox.' } catch (e: any) { error.value = e.message }
}
async function submit() {
  error.value = ''
  if (!email.value || !password.value) { error.value = 'Enter your email and password'; return }
  busy.value = true
  try {
    await signIn(email.value.trim(), password.value)
    if (profile.value?.role === 'customer') { await navigateTo('/'); return }
    const next = String(route.query.next || ''); await navigateTo(next.startsWith('/') && !next.startsWith('//') ? next : '/')
  }
  catch (e: any) { error.value = e.message || 'Something went wrong' } finally { busy.value = false }
}
</script>
