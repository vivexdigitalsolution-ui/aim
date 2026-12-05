<template>
  <AuthShell :kind="sent ? 'sent' : 'register'">
    <div v-if="sent" class="aform">
      <span class="tick" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M5 12l5 5L20 7" /></svg></span>
      <h1>Account created</h1>
      <p v-if="confirmEmail">First open the email we sent to <b>{{ sentTo }}</b> and confirm your address. Check the spam folder too.</p>
      <p>Our team will check your details. You can sign in once your account is approved.</p>
      <p v-if="info?.support" class="intro">Questions? Contact us: <b class="contact">{{ info.support }}</b></p>
      <NuxtLink to="/login" class="abtn ghost">Back to sign in</NuxtLink>
    </div>
    <template v-else>
      <nav class="atabs" aria-label="Sign in or register"><NuxtLink to="/login">Sign in</NuxtLink><NuxtLink to="/register" class="on" aria-current="page">New dealer</NuxtLink></nav>
      <form class="aform" novalidate @submit.prevent="submit">
        <div><h1>Create your account</h1><p class="intro">For car dealer businesses. All fields are needed.</p></div>
        <label class="afield">Company name<input v-model="f.company" autocomplete="organization" maxlength="120" /></label>
        <label class="afield">Your name<input v-model="f.contact" autocomplete="name" maxlength="120" /></label>
        <label class="afield">Phone / WhatsApp<input v-model="f.phone" type="tel" autocomplete="tel" placeholder="+60" maxlength="30" /></label>
        <label class="afield">Email<input v-model="f.email" type="email" autocomplete="email" placeholder="you@company.com" /><small>Sign-in codes go to this email.</small></label>
        <div class="afield">
          <label for="newpw">Password</label>
          <div class="apw"><input id="newpw" v-model="f.password" :type="show ? 'text' : 'password'" autocomplete="new-password" placeholder="At least 8 characters" /><button type="button" :aria-pressed="show" @click="show = !show">{{ show ? 'Hide' : 'Show' }}</button></div>
        </div>
        <ReferralCode v-model="refCode" class="afield" />
        <div class="acheck">
          <input id="agree" v-model="f.agree" type="checkbox" />
          <label for="agree">I agree to the <a href="/terms" target="_blank" rel="noopener">Terms and Conditions</a> and have read the <a href="/privacy" target="_blank" rel="noopener">Privacy Policy</a>. One login is for one dealer business and must not be shared.<template v-if="isPartner"> The first subscription is 2 months; renewal needs a car bought with us in the period, or the account is suspended.</template></label>
        </div>
        <div v-if="error" class="err" role="alert">{{ error }}</div>
        <button type="submit" class="abtn" :disabled="busy">{{ busy ? 'Creating ...' : 'Create account' }}</button>
        <p class="acentre">Already have an account? <NuxtLink to="/login" class="alink">Sign in</NuxtLink></p>
      </form>
    </template>
  </AuthShell>
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
const { signUp, signOut } = useAuth()
const { isPartner, look } = useLook()
const { info, load } = useSigninInfo()
const f = reactive({ company: '', contact: '', phone: '', email: '', password: '', agree: false })
const refCode = ref('')
const show = ref(false), busy = ref(false), error = ref(''), sent = ref(false), confirmEmail = ref(false), sentTo = ref('')

/** The first thing still missing, in words the person can act on. */
function missing(): string {
  if (!f.company.trim()) return 'Enter your company name'
  if (!f.contact.trim()) return 'Enter your name'
  if (f.phone.replace(/\D/g, '').length < 7) return 'Enter your phone or WhatsApp number'
  if (!/^\S+@\S+\.\S+$/.test(f.email.trim())) return 'Enter a valid email'
  if (f.password.length < 8) return 'Choose a password of at least 8 characters'
  if (!f.agree) return 'Tick the box to agree to the Terms and Conditions'
  return ''
}
async function submit() {
  error.value = missing()
  if (error.value) return
  busy.value = true
  try {
    const email = f.email.trim()
    // the database saves the acceptance with its own clock (update 73); the account waits for staff approval
    const data: any = await signUp(email, f.password, { company_name: f.company.trim(), contact_name: f.contact.trim(), phone: f.phone.trim(), whatsapp: f.phone.trim(), terms_version: LEGAL_VERSION, app_version: look.value, ...(refCode.value ? { referral_code: refCode.value } : {}) })
    confirmEmail.value = !data?.session          // no session yet: Supabase is waiting for the email to be confirmed
    if (data?.session) await signOut()           // signed in at once, but nothing is open before approval
    sentTo.value = email; sent.value = true; f.password = ''
    load()
    if (import.meta.client) window.scrollTo(0, 0)
  } catch (e: any) {
    error.value = /already registered|already been registered/i.test(e.message) ? 'This email already has an account. Sign in, or use “Forgot password?”.' : /rate limit|too many/i.test(e.message) ? 'Too many tries. Wait a few minutes, then try again.' : e.message || 'Something went wrong'
  } finally { busy.value = false }
}
</script>

<style scoped>
.tick { width: 56px; height: 56px; border-radius: 50%; background: var(--okbg); display: grid; place-items: center; }
.tick svg { width: 28px; height: 28px; fill: none; stroke: var(--ok); stroke-width: 2.5; }
.contact { overflow-wrap: anywhere; }
</style>
