<template>
  <div class="card verifybox">
    <h1>Check it is you</h1>
    <p class="muted">This account was last used on another device. Only one device can use it at a time. To use it here, enter a code we send to <b>{{ masked }}</b>.</p>
    <p class="muted small">Please do not share your login. An account used on more than {{ info.max }} different devices is suspended.</p>
    <template v-if="sent">
      <label>Code from the email<input v-model="code" inputmode="numeric" autocomplete="one-time-code" maxlength="10" @keyup.enter="confirm" /></label>
      <button class="btn" :disabled="busy || code.trim().length < 6" @click="confirm">Use this device</button>
      <button class="btn ghost" :disabled="busy || wait > 0" @click="send">{{ wait > 0 ? `Send again in ${wait} s` : 'Send the code again' }}</button>
    </template>
    <button v-else class="btn" :disabled="busy" @click="send">Email me a code</button>
    <div v-if="error" class="err">{{ error }}</div>
    <div v-if="note" class="okmsg">{{ note }}</div>
    <button class="btn ghost" @click="logout">Sign out</button>
  </div>
</template>

<script setup lang="ts">
const { user, sendDeviceCode, confirmDeviceCode, signOut } = useAuth()
const { state, info } = useDeviceLock()
const code = ref(''), sent = ref(false), busy = ref(false), error = ref(''), note = ref(''), wait = ref(0)
const masked = computed(() => String(user.value?.email || '').replace(/^(.{1,2})[^@]*(@.*)$/, '$1•••$2'))
let timer: ReturnType<typeof setInterval> | undefined

async function send() {
  busy.value = true; error.value = ''; note.value = ''
  try {
    await sendDeviceCode()
    sent.value = true; note.value = 'Code sent. Check your inbox and the spam folder.'
    wait.value = 60; clearInterval(timer)
    timer = setInterval(() => { if (--wait.value <= 0) clearInterval(timer) }, 1000)
  } catch (e: any) { error.value = /rate|seconds|too many/i.test(e.message) ? 'Too many codes were asked for. Wait a few minutes, then try again.' : e.message || 'The code could not be sent' } finally { busy.value = false }
}
async function confirm() {
  if (code.value.trim().length < 6) return
  busy.value = true; error.value = ''; note.value = ''
  try {
    await confirmDeviceCode(code.value.trim())
    if (state.value === 'suspended') await navigateTo('/pending')
    else if (state.value === 'ok') await navigateTo('/')
    else error.value = 'This code did not work. Ask for a new one.'
  } catch (e: any) { error.value = /expired|invalid/i.test(e.message) ? 'That code is wrong or too old. Ask for a new one.' : e.message || 'Something went wrong' } finally { busy.value = false }
}
async function logout() { await signOut(); await navigateTo('/login') }
onBeforeUnmount(() => clearInterval(timer))
</script>

<style scoped>
.verifybox { width: 100%; max-width: 420px; margin: 24px auto; display: grid; gap: 12px; box-sizing: border-box; }
.verifybox h1 { margin: 0; }
.verifybox p { margin: 0; }
.verifybox label { display: grid; gap: 5px; }
.verifybox input { width: 100%; box-sizing: border-box; font-size: 20px; letter-spacing: 4px; }
.verifybox .btn { min-height: 44px; }
</style>
