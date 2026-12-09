<template>
  <div style="max-width: 820px">
    <h1>Security</h1>
    <p class="sub">Two-step sign-in: after the password, a 6-digit code from an authenticator app on the person's phone.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="done" class="okmsg" role="status" style="margin-bottom: 12px">{{ done }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="data">
      <div class="card box" aria-label="Your second step">
        <h2>Your phone</h2>
        <div v-if="mine?.enrolled">Set up. You are asked for the code when you sign in.</div>
        <div v-else>Not set up yet.</div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start">
          <button v-if="!mine?.enrolled" type="button" class="btn" @click="navigateTo('/two-step?setup=1')">Set up my phone</button>
          <button v-else type="button" class="btn ghost" :disabled="busy" @click="replace">Use a new phone</button>
        </div>
      </div>

      <div class="card box" aria-label="For all staff">
        <h2>All staff and admin</h2>
        <div><b>{{ data.on ? 'On: the code is required.' : 'Off: a password is enough for anyone who has not set up a phone.' }}</b></div>
        <p class="muted small">When it is on, a staff or admin sign-in with only a password can see and change nothing, in the hub or anywhere else. Anyone without a phone set up is asked to do it at their next sign-in. Dealers are not affected.</p>
        <template v-if="isAdmin">
          <div v-if="!data.on && !passed" class="chip warn">First set up your own phone, then sign in with the code</div>
          <div class="row wrap" style="gap: 8px; justify-content: flex-start">
            <button v-if="!data.on" type="button" class="btn" :disabled="busy || !passed" @click="set(true)">Require it for all staff</button>
            <button v-else type="button" class="btn ghost down" :disabled="busy" @click="set(false)">Switch off</button>
          </div>
        </template>
        <div v-else class="muted small">Only an admin can change this.</div>
      </div>

      <div class="card" style="margin-top: 14px; overflow-x: auto">
        <h2 style="margin-bottom: 8px">People</h2>
        <div v-for="p in data.people" :key="p.id" class="who">
          <span class="n"><b>{{ p.name }}</b><span class="muted small">{{ p.email }}</span></span>
          <span class="chip">{{ ({ admin: 'Admin', japan: 'Japan staff', manager: 'Manager', accounts: 'Accounts' } as Record<string, string>)[p.role] || 'Staff' }}<template v-if="p.status !== 'active'"> · {{ p.status }}</template></span>
          <span class="chip" :class="p.enrolled ? 'ok' : 'warn'">{{ p.enrolled ? 'Phone set up' : 'No phone yet' }}</span>
          <button v-if="isAdmin && p.enrolled && p.id !== user?.id" type="button" class="btn ghost sm" :disabled="busy" @click="reset(p)">Reset</button>
        </div>
      </div>
      <p class="muted small" style="margin-top: 10px">Reset is for a lost or changed phone: the old phone is forgotten, the person is signed out, and sets up again at the next sign-in. Keep a second admin, so that one admin can always reset the other.</p>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { user, isAdmin } = useAuth()
const { forget } = useTwoStep()
const loading = ref(true), busy = ref(false), err = ref(''), done = ref(''), passed = ref(false)
const data = ref<{ on: boolean; people: { id: string; name: string; email: string; role: string; status: string; enrolled: boolean }[] } | null>(null)
const mine = computed(() => data.value?.people.find((p) => p.id === user.value?.id))

async function load() {
  const [list, aal] = await Promise.all([db.rpc('staff_two_step_list'), db.auth.mfa.getAuthenticatorAssuranceLevel()])
  if (list.error) throw list.error
  data.value = list.data as any
  passed.value = aal.data?.currentLevel === 'aal2'
}
async function run(fn: () => PromiseLike<{ error: any }>, message: string) {
  busy.value = true; err.value = ''; done.value = ''
  const { error } = await fn()
  busy.value = false
  if (error) { err.value = error.message; return false }
  forget(); done.value = message
  await load().catch((e) => { err.value = e.message })
  return true
}
async function set(on: boolean) {
  const question = on ? 'Require the code for all staff and admin? Anyone without a phone set up is asked to do it at their next sign-in.' : 'Switch the requirement off? A password will be enough for anyone who has not set up a phone.'
  if (!(await askYes(question, { title: 'Two-step sign-in', ok: on ? 'Require it' : 'Switch off', danger: !on }))) return
  await run(() => db.rpc('staff_two_step_set', { p_on: on }), on ? 'Two-step sign-in is now required.' : 'Two-step sign-in is no longer required.')
}
async function reset(p: { id: string; name: string }) {
  if (!(await askYes(`Forget ${p.name}'s phone? They are signed out and set up again at the next sign-in.`, { title: 'Reset second step', ok: 'Reset', danger: true }))) return
  await run(() => db.rpc('staff_two_step_reset', { p_user: p.id }), `${p.name} can set up a phone again.`)
}
async function replace() {
  if (!(await askYes('Forget your present phone and set up a new one now? Keep the new phone ready.', { title: 'Use a new phone', ok: 'Continue' }))) return
  busy.value = true; err.value = ''
  const { data: f } = await db.auth.mfa.listFactors()
  for (const x of ((f as any)?.all || []) as { id: string }[]) {
    const { error } = await db.auth.mfa.unenroll({ factorId: x.id })
    if (error) { busy.value = false; err.value = /aal2/i.test(error.message) ? 'Sign out, sign in again with the code, then try this.' : error.message; return }
  }
  forget(); location.assign('/two-step?setup=1')
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = /staff_two_step_list|PGRST202/.test(`${e.code} ${e.message}`) ? 'Run database update 90 (supabase/migrations/90_staff_two_step.sql) in the Supabase SQL editor.' : e.message } finally { loading.value = false } })
</script>

<style scoped>
.box { display: grid; gap: 10px; margin-bottom: 14px; justify-items: start; }
.box h2 { margin: 0; } .box p { margin: 0; }
.who { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 12px; border-top: 1px solid var(--line); padding: 10px 0; }
.who .n { display: grid; flex: 1 1 220px; min-width: 0; overflow-wrap: anywhere; }
</style>
