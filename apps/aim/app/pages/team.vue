<template>
  <div class="om">
    <h1>My team</h1>
    <p class="sub">Your own marketing people. Each gets their own invite link. Their dealers and commission come to your company; sharing it with them is up to you.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>
    <div v-if="loading && !d" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-if="d">
      <div class="card" aria-label="Team">
        <h2>People</h2>
        <p v-if="!(d.team || []).length" class="muted small">No one yet. Invite your first person below.</p>
        <div v-for="t in d.team" :key="t.id" class="omline"><span><b>{{ t.name }}</b><br /><span class="muted small">{{ t.email }} · {{ t.dealers }} dealer{{ t.dealers === 1 ? '' : 's' }}</span></span>
          <span class="omrow"><span class="chip" :class="t.status === 'active' ? 'ok' : 'warn'">{{ t.status === 'active' ? 'Active' : 'Paused' }}</span>
            <button type="button" class="btn ghost sm" @click="setActive(t, t.status !== 'active')">{{ t.status === 'active' ? 'Pause' : 'Restart' }}</button></span></div>
      </div>
      <form class="card" aria-label="Invite" novalidate @submit.prevent="invite">
        <h2>Invite a team member</h2>
        <div class="omgrid">
          <label class="f">Name<input v-model="nu.name" autocomplete="off" /></label>
          <label class="f">Email<input v-model="nu.email" type="email" autocomplete="off" /></label>
        </div>
        <div v-if="fErr" class="err" style="margin: 8px 0">{{ fErr }}</div>
        <button class="btn omb" :disabled="busy">{{ busy ? 'Sending ...' : 'Send invitation' }}</button>
      </form>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { d, err, loading, load } = usePartner()
const ok = ref(''), fErr = ref(''), busy = ref(false), nu = reactive({ name: '', email: '' })
async function fnError(error: any) { let m = error.message; try { const b = await error.context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } return m }
async function invite() {
  fErr.value = ''; ok.value = ''
  const email = nu.email.trim().toLowerCase()
  if (!nu.name.trim()) { fErr.value = 'Type their name'; return }
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { fErr.value = 'Type a valid email address'; return }
  if (!await askYes(`Send an invitation to ${email}? They will join your team as marketing.`, { title: 'Invite a team member', ok: 'Send invitation', cancel: 'Not yet' })) return
  busy.value = true
  try {
    const { data, error } = await db.functions.invoke('create-user', { body: { email, role: 'marketing', contact_name: nu.name.trim(), redirect_to: location.origin + '/reset' } })
    if (error) throw new Error(await fnError(error))
    if (data?.error) throw new Error(data.error)
    ok.value = `Invitation sent to ${data.email}.`; nu.name = ''; nu.email = ''
    await load(true)
  } catch (e: any) { fErr.value = e.message } finally { busy.value = false }
}
async function setActive(t: any, on: boolean) {
  if (!await askYes(on ? `Restart ${t.name}?` : `Pause ${t.name}? They can no longer sign in, and their dealers earn nothing while paused.`, { title: on ? 'Restart' : 'Pause', ok: on ? 'Restart' : 'Pause', cancel: 'Keep as is', danger: !on })) return
  err.value = ''; ok.value = ''
  const { error } = await db.rpc('partner_team_set', { p_id: t.id, p_active: on })
  if (error) { err.value = error.message; return }
  await load(true)
}
onMounted(() => load(true))
</script>
