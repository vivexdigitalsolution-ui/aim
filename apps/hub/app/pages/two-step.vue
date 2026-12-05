<template>
  <div class="hubauth">
    <form class="card box" novalidate @submit.prevent="verify">
      <div class="brand" style="padding: 0"><div class="logo">HUB</div><div><b>PAW-J Hub</b><small>Staff only</small></div></div>
      <template v-if="mode === 'enrol'">
        <div class="muted small">First time only</div>
        <h1>Set up your phone</h1>
        <p class="muted small">Install <b>Google Authenticator</b> or <b>Microsoft Authenticator</b>, add an account in it, and scan this square. Then type the 6-digit code the app shows.</p>
        <img v-if="qr" :src="qr" alt="Square to scan with the authenticator app" class="qr" />
        <details v-if="secret" class="small"><summary>Cannot scan? Type this key in the app</summary><code class="key">{{ secret }}</code></details>
      </template>
      <template v-else-if="mode === 'code'">
        <div class="muted small">Step 2 of 2</div>
        <h1>Enter the 6-digit code</h1>
        <p class="muted small">Open the authenticator app on your phone.</p>
      </template>
      <h1 v-else>One moment ...</h1>
      <template v-if="mode !== 'wait'">
        <label class="f">Code<input ref="box" v-model="code" inputmode="numeric" autocomplete="one-time-code" maxlength="7" placeholder="123456" /></label>
      </template>
      <div v-if="error" class="err" role="alert">{{ error }}</div>
      <button v-if="mode !== 'wait'" type="submit" class="btn" :disabled="busy || digits.length !== 6">{{ busy ? 'Checking ...' : mode === 'enrol' ? 'Finish' : 'Sign in' }}</button>
      <p v-if="mode === 'code'" class="muted small">Lost your phone? An admin can reset your second step.</p>
      <button type="button" class="btn ghost" @click="leave">{{ voluntary ? 'Not now' : 'Sign out' }}</button>
    </form>
  </div>
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
const db = useDb()
const route = useRoute()
const { user, signOut } = useAuth()
const { forget } = useTwoStep()
const mode = ref<'wait' | 'code' | 'enrol'>('wait'), voluntary = ref(false)
const code = ref(''), qr = ref(''), secret = ref(''), error = ref(''), busy = ref(false), box = ref<HTMLInputElement | null>(null)
let factorId = ''
const digits = computed(() => code.value.replace(/\D/g, ''))
const next = () => { const n = String(route.query.next || ''); return n.startsWith('/') && !n.startsWith('//') && !n.startsWith('/two-step') ? n : '/' }

async function start() {
  const { data, error: e } = await db.auth.mfa.listFactors()
  if (e) throw e
  const all = ((data as any)?.all || []) as { id: string; factor_type: string; status: string }[]
  const ready = all.find((f) => f.factor_type === 'totp' && f.status === 'verified')
  if (ready) {
    const { data: aal } = await db.auth.mfa.getAuthenticatorAssuranceLevel()
    if (aal?.currentLevel === 'aal2') { await navigateTo(next()); return }
    factorId = ready.id; mode.value = 'code'
  } else {
    voluntary.value = route.query.setup === '1'
    // a set-up that was never finished is thrown away: its square can no longer be shown
    for (const f of all.filter((x) => x.status === 'unverified')) await db.auth.mfa.unenroll({ factorId: f.id })
    const made = await db.auth.mfa.enroll({ factorType: 'totp', issuer: 'PAW-J Hub', friendlyName: `Phone ${new Date().toISOString().slice(0, 19)}` })
    if (made.error) throw made.error
    factorId = made.data.id; qr.value = made.data.totp.qr_code; secret.value = made.data.totp.secret; mode.value = 'enrol'
  }
  await nextTick(); box.value?.focus()
}
async function verify() {
  if (digits.value.length !== 6 || busy.value) return
  busy.value = true; error.value = ''
  const { error: e } = await db.auth.mfa.challengeAndVerify({ factorId, code: digits.value })
  if (e) { busy.value = false; code.value = ''; error.value = /invalid|expired|code/i.test(e.message) ? 'That code is not right. Wait for the next one in the app and try again.' : e.message; return }
  forget()
  // a fresh load: everything is read again with the new sign-in
  location.replace(next())
}
async function leave() {
  forget()
  if (voluntary.value) { await navigateTo('/security'); return }
  await signOut(); await navigateTo('/login')
}
onMounted(async () => {
  if (!user.value) { await navigateTo('/login'); return }
  try { await start() } catch (e: any) { error.value = e.message || 'The second step could not be started. Sign out and try again.' }
})
</script>

<style scoped>
.hubauth { min-height: 100%; display: grid; place-items: center; padding: 16px; }
.box { width: 360px; max-width: 100%; display: grid; gap: 12px; padding: 22px; }
.box label { display: grid; gap: 6px; }
.box input, .box .btn { width: 100%; height: 44px; }
.box input { font-size: 22px; letter-spacing: 6px; text-align: center; }
.qr { width: 190px; height: 190px; justify-self: center; background: #fff; border-radius: 12px; padding: 8px; }
.key { display: block; margin-top: 6px; overflow-wrap: anywhere; user-select: all; }
</style>
