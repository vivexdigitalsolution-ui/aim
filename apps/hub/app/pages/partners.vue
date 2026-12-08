<template>
  <div class="om" style="max-width: 1100px">
    <h1>Partners</h1>
    <p class="sub">Marketing people (ours) and distributors (partner companies) who bring dealers to AIM and Lite. They never open the hub. A dealer who signs up through their link is theirs for {{ d?.months ?? 2 }} months; each car earns {{ commRM(d?.fee) }}, set in <NuxtLink to="/commission">Commission setup</NuxtLink>.</p>

    <div v-if="!isAdmin" class="card" role="alert">Only an admin can manage partners.</div>
    <template v-else>
      <div v-if="err" class="err" role="alert" style="margin-bottom: 12px">{{ err }}</div>
      <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>

      <div class="two">
        <form class="card" aria-label="Add a distributor" novalidate @submit.prevent="add('distributor')">
          <h2>Add a distributor</h2>
          <label class="f">Company name<input v-model="dn.company" autocomplete="off" /></label>
          <label class="f">Owner's name<input v-model="dn.name" autocomplete="off" /></label>
          <label class="f">Owner's email<input v-model="dn.email" type="email" autocomplete="off" /></label>
          <button class="btn pri" :disabled="busy">Send invitation</button>
        </form>
        <form class="card" aria-label="Add a marketing person" novalidate @submit.prevent="add('marketing')">
          <h2>Add a marketing person</h2>
          <label class="f">Name<input v-model="mn.name" autocomplete="off" /></label>
          <label class="f">Email<input v-model="mn.email" type="email" autocomplete="off" /></label>
          <label class="f">Works for<select v-model="mn.under"><option value="">Our company</option><option v-for="x in d?.distributors || []" :key="x.id" :value="x.id">{{ x.name }}</option></select></label>
          <button class="btn pri" :disabled="busy">Send invitation</button>
        </form>
      </div>

      <div class="card" aria-label="Distributors">
        <h2>Distributors <span class="muted small">({{ d?.distributors?.length || 0 }})</span></h2>
        <div v-if="loading" class="muted">Loading ...</div>
        <p v-else-if="!d?.distributors?.length" class="muted small">None yet.</p>
        <div v-else class="tw"><table class="t">
          <thead><tr><th>Company</th><th>Owner</th><th class="r">Dealers</th><th class="r">Team</th><th class="r">Owed (RM)</th><th>Code</th><th>Status</th><th>How paid</th><th /></tr></thead>
          <tbody><tr v-for="x in d.distributors" :key="x.id"><td><b>{{ x.name }}</b><br /><span class="muted small">{{ x.email }}</span></td><td>{{ x.owner || '—' }}</td><td class="r">{{ x.dealers }}</td><td class="r">{{ x.team }}</td><td class="r">{{ Number(x.owed).toLocaleString() }}</td><td>{{ x.code }}</td>
            <td><span class="chip" :class="x.status === 'active' ? 'ok' : 'warn'">{{ x.status }}</span></td><td class="small">{{ x.note || '—' }}</td>
            <td class="nowrap"><button type="button" class="btn ghost sm" @click="editNote(x)">Note</button> <button type="button" class="btn ghost sm" @click="setStatus(x, x.status === 'active' ? 'suspended' : 'active')">{{ x.status === 'active' ? 'Suspend' : 'Reactivate' }}</button></td></tr></tbody></table></div>
      </div>

      <div class="card" aria-label="Marketing people">
        <h2>Marketing people <span class="muted small">({{ d?.marketing?.length || 0 }})</span></h2>
        <p v-if="!loading && !d?.marketing?.length" class="muted small">None yet.</p>
        <div v-else-if="d" class="tw"><table class="t">
          <thead><tr><th>Name</th><th>Works for</th><th class="r">Dealers</th><th class="r">Waiting</th><th class="r">Owed (RM)</th><th>Code</th><th>Status</th><th>How paid</th><th /></tr></thead>
          <tbody><tr v-for="x in d.marketing" :key="x.id"><td><b>{{ x.name }}</b><br /><span class="muted small">{{ x.email }}</span></td><td>{{ x.under_name || 'Our company' }}</td><td class="r">{{ x.dealers }}</td><td class="r">{{ x.leads }}</td>
            <td class="r">{{ x.under ? 'paid to company' : Number(x.owed).toLocaleString() }}</td><td>{{ x.code }}</td>
            <td><span class="chip" :class="x.status === 'active' ? 'ok' : 'warn'">{{ x.status }}</span></td><td class="small">{{ x.note || '—' }}</td>
            <td class="nowrap"><button type="button" class="btn ghost sm" @click="editNote(x)">Note</button> <button type="button" class="btn ghost sm" @click="setStatus(x, x.status === 'active' ? 'suspended' : 'active')">{{ x.status === 'active' ? 'Suspend' : 'Reactivate' }}</button></td></tr></tbody></table></div>
        <p class="muted small" style="margin-top: 10px">Owed is commission earned or approved but not yet paid. Approve and pay it in Commission, as for introducers.</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin } = useAuth()
const d = ref<any>(null), loading = ref(true), err = ref(''), ok = ref(''), busy = ref(false)
const dn = reactive({ company: '', name: '', email: '' }), mn = reactive({ name: '', email: '', under: '' })
async function fnError(error: any) { let m = error.message; try { const b = await error.context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } return m }
async function load() {
  const { data, error } = await db.rpc('partner_admin')
  if (error) { err.value = commMissing(error) ? 'Run database update 103 first.' : error.message; return }
  d.value = data
}
async function add(kind: 'distributor' | 'marketing') {
  err.value = ''; ok.value = ''
  const f = kind === 'distributor' ? dn : mn
  const email = f.email.trim().toLowerCase()
  if (kind === 'distributor' && !dn.company.trim()) { err.value = 'Type the company name'; return }
  if (kind === 'marketing' && !mn.name.trim()) { err.value = 'Type the name'; return }
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { err.value = 'Type a valid email address'; return }
  const who = kind === 'distributor' ? dn.company.trim() : mn.name.trim()
  if (!await askYes(`Send an invitation to ${email} as ${kind === 'distributor' ? 'distributor' : 'marketing'} (${who})?`, { title: kind === 'distributor' ? 'Add a distributor' : 'Add a marketing person', ok: 'Send invitation', cancel: 'Not yet' })) return
  busy.value = true
  try {
    const body: any = { email, role: kind, contact_name: (kind === 'distributor' ? dn.name : mn.name).trim() || null, redirect_to: location.origin + '/reset' }
    if (kind === 'distributor') body.company_name = dn.company.trim()
    else body.distributor_id = mn.under || null
    const { data, error } = await db.functions.invoke('create-user', { body })
    if (error) throw new Error(await fnError(error))
    if (data?.error) throw new Error(data.error)
    if (data.role !== kind) throw new Error('The invitation went out, but the account function is an old copy: this account was made as ' + data.role + '. Deploy create-user again, then fix it.')
    ok.value = `Invitation sent to ${data.email}.`
    if (kind === 'distributor') { dn.company = ''; dn.name = ''; dn.email = '' } else { mn.name = ''; mn.email = ''; mn.under = '' }
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function setStatus(x: any, status: 'active' | 'suspended') {
  if (!await askYes(status === 'suspended' ? `Suspend ${x.name}? They can no longer sign in and their dealers earn nothing meanwhile.` : `Reactivate ${x.name}?`, { title: status === 'suspended' ? 'Suspend' : 'Reactivate', ok: status === 'suspended' ? 'Suspend' : 'Reactivate', cancel: 'Keep as is', danger: status === 'suspended' })) return
  err.value = ''; ok.value = ''
  const up: any = { status }; if (status === 'suspended') up.suspended_reason = 'Suspended by an admin'
  const { error } = await db.from('profiles').update(up).eq('id', x.id)
  if (error) { err.value = error.message; return }
  await load()
}
async function editNote(x: any) {
  const t = await askText(`How is ${x.name} paid? Only admins see this.`, { title: 'Payment note', ok: 'Save', cancel: 'Cancel', label: 'Note' })
  if (t === null) return
  err.value = ''; ok.value = ''
  const { error } = await db.rpc('partner_note', { p_id: x.id, p_note: t })
  if (error) { err.value = error.message; return }
  await load()
}
onMounted(async () => { try { await load() } finally { loading.value = false } })
</script>

<style scoped>
.two { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 14px; margin-bottom: 14px; }
.tw { overflow-x: auto; }
.t { width: 100%; border-collapse: collapse; } .t th, .t td { text-align: left; padding: 8px 6px; border-bottom: 1px solid var(--line); font-size: 14px; vertical-align: top; }
.t th { color: var(--mu); font-weight: 500; } .t .r { text-align: right; } .nowrap { white-space: nowrap; }
</style>
