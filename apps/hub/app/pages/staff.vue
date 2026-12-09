<template>
  <div style="max-width: 980px">
    <h1>Staff accounts</h1>
    <p class="sub">Only an admin makes staff, Japan staff and admin accounts. We email an invitation; the person chooses their own password and then sets up the phone code.</p>

    <div v-if="!isAdmin" class="card" role="alert">Only an admin can manage staff accounts.</div>
    <template v-else>
      <div v-if="err" class="err" role="alert" style="margin-bottom: 12px">{{ err }}</div>
      <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>

      <div class="card" aria-label="Invite a staff member">
        <h2>Invite a staff member</h2>
        <div class="grid3">
          <label class="f">Name<input v-model="nu.contact_name" autocomplete="off" /></label>
          <label class="f">Email *<input v-model="nu.email" type="email" autocomplete="off" /></label>
          <label class="f">Role<select v-model="nu.role"><option v-for="r in ROLES" :key="r.key" :value="r.key">{{ r.label }}</option></select></label>
        </div>
        <p class="small muted" style="margin: 10px 0">{{ ROLES.find((r) => r.key === nu.role)?.note }}</p>
        <button type="button" class="btn pri" :disabled="busy || !nu.email.trim()" @click="invite">Send invitation</button>
      </div>

      <div class="card" aria-label="Accounts">
        <h2>Accounts <span class="muted small">({{ rows.length }})</span></h2>
        <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
        <div class="tw"><table v-if="!loading" class="t">
          <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th><th>Added</th><th class="actcell"><span class="sr">Actions</span></th></tr></thead>
          <tbody>
            <tr v-for="r in rows" :key="r.id">
              <td data-l="Name"><b>{{ r.contact_name || r.company_name || '—' }}</b> <span v-if="r.id === me" class="chip">you</span></td>
              <td data-l="Email">{{ r.email }}</td>
              <td data-l="Role">
                <select v-if="r.id !== me" :value="r.role" :aria-label="'Role of ' + (r.contact_name || r.email)" :disabled="busy" @change="changeRole(r, ($event.target as HTMLSelectElement).value, $event)"><option v-for="x in ROLES" :key="x.key" :value="x.key">{{ x.short }}</option></select>
                <span v-else class="chip ac">{{ ROLES.find((x) => x.key === r.role)?.short }}</span>
              </td>
              <td data-l="Status"><span class="chip" :class="r.status === 'active' ? 'ok' : r.status === 'suspended' ? 'bad' : ''">{{ r.status === 'active' ? 'Active' : r.status === 'suspended' ? 'Suspended' : r.status }}</span></td>
              <td data-l="Added" class="muted small">{{ r.created_at ? new Date(r.created_at).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }) : '' }}</td>
              <td class="actcell"><div class="acts">
                <template v-if="r.id !== me">
                  <button type="button" class="btn ghost sm" :disabled="busy" @click="resend(r)">Send sign-in link again</button>
                  <button v-if="r.status === 'active'" type="button" class="btn ghost sm down" :disabled="busy" @click="setStatus(r, 'suspended')">Suspend</button>
                  <button v-else type="button" class="btn ghost sm" :disabled="busy" @click="setStatus(r, 'active')">Reactivate</button>
                </template>
              </div></td>
            </tr>
            <tr v-if="!rows.length"><td colspan="6" class="muted">No staff accounts yet.</td></tr>
          </tbody>
        </table></div>
        <p class="small muted" style="margin-bottom: 0">Every change asks first. You cannot change your own account here. Suspending a person signs them out of the hub at their next screen.</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { user, isAdmin } = useAuth()
const me = computed(() => user.value?.id)
const ROLES = [
  { key: 'manager', label: 'Manager (runs the office)', short: 'Manager', note: 'A manager sees margins, commission, KPIs and settings screens as set in Access control. They cannot add or change staff accounts.' },
  { key: 'staff', label: 'Staff (works on dealers, bids and cars)', short: 'Staff', note: 'Staff work on dealers, bids, cars and orders. They cannot add or change staff accounts.' },
  { key: 'accounts', label: 'Accounts (money and invoices)', short: 'Accounts', note: 'Accounts see the money and invoice screens only, as set in Access control.' },
  { key: 'japan', label: 'Japan staff (Japan screens only)', short: 'Japan staff', note: 'Japan staff see the Japan car files, cash flow and shipping screens only.' },
  { key: 'admin', label: 'Admin (everything, can add staff)', short: 'Admin', note: 'An admin can do everything and can add, change and suspend staff. Give this to as few people as possible.' },
]
const rows = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), ok = ref('')
const nu = reactive({ email: '', contact_name: '', role: 'staff' })

async function load() {
  loading.value = true
  const { data, error } = await db.from('profiles').select('id, email, contact_name, company_name, role, status, created_at').in('role', ['staff', 'manager', 'accounts', 'japan', 'admin']).order('created_at')
  if (error) err.value = error.message
  rows.value = data || []; loading.value = false
}
async function fnError(error: any) { let m = error.message; try { const b = await error.context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } return m }
async function invite() {
  err.value = ''; ok.value = ''
  const email = nu.email.trim().toLowerCase()
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { err.value = 'Type a valid email address'; return }
  const label = ROLES.find((r) => r.key === nu.role)!.short
  if (!await askYes(`Send an invitation to ${email} as ${label}?`, { title: 'Invite a staff member', ok: 'Send invitation', cancel: 'Not yet', danger: nu.role === 'admin' })) return
  busy.value = true
  try {
    const { data, error } = await db.functions.invoke('create-user', { body: { email, role: nu.role, contact_name: nu.contact_name.trim() || null, redirect_to: location.origin + '/reset' } })
    if (error) throw new Error(await fnError(error))
    if (data?.error) throw new Error(data.error)
    // an old copy of the account function would make a dealer instead
    if (data.role !== nu.role) throw new Error('The invitation went out, but the account function is an old copy: this account was made as ' + data.role + '. Deploy create-user again, then fix it here.')
    ok.value = `Invitation sent to ${data.email}.`; nu.email = ''; nu.contact_name = ''; nu.role = 'staff'
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function resend(r: any) {
  if (!await askYes(`Email ${r.email} a link to choose a password again?`, { title: 'Send the link again', ok: 'Send', cancel: 'Not now' })) return
  err.value = ''; ok.value = ''; busy.value = true
  const { error } = await db.auth.resetPasswordForEmail(r.email, { redirectTo: location.origin + '/reset' })
  busy.value = false
  if (error) err.value = error.message; else ok.value = `A link was sent to ${r.email}.`
}
async function setStatus(r: any, status: 'active' | 'suspended') {
  const name = r.contact_name || r.email
  if (!await askYes(status === 'suspended' ? `Suspend ${name}? They can no longer use the hub.` : `Reactivate ${name}?`, { title: status === 'suspended' ? 'Suspend' : 'Reactivate', ok: status === 'suspended' ? 'Suspend' : 'Reactivate', cancel: 'Keep as is', danger: status === 'suspended' })) return
  err.value = ''; ok.value = ''; busy.value = true
  const { error } = await db.from('profiles').update({ status, suspended_reason: status === 'suspended' ? 'Suspended by an admin' : null }).eq('id', r.id)
  busy.value = false
  if (error) { err.value = error.message; return }
  ok.value = status === 'suspended' ? `${name} is suspended.` : `${name} is active again.`; await load()
}
async function changeRole(r: any, role: string, ev: Event) {
  const label = ROLES.find((x) => x.key === role)!.short, name = r.contact_name || r.email
  if (!await askYes(`Change ${name} to ${label}?`, { title: 'Change the role', ok: 'Change', cancel: 'Keep', danger: role === 'admin' })) { (ev.target as HTMLSelectElement).value = r.role; return }
  err.value = ''; ok.value = ''; busy.value = true
  const { error } = await db.from('profiles').update({ role }).eq('id', r.id)
  busy.value = false
  if (error) { err.value = error.message; (ev.target as HTMLSelectElement).value = r.role; return }
  ok.value = `${name} is now ${label}.`; await load()
}
onMounted(() => { if (isAdmin.value) load() })
watch(isAdmin, (a) => { if (a) load() })
</script>

<style scoped>
.grid3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; }
.card { margin-bottom: 14px; }
.tw { overflow-x: auto; }
.t { width: 100%; border-collapse: collapse; } .t th { text-align: left; color: var(--mu); font-weight: 500; font-size: 12px; padding: 8px 6px; border-bottom: 1px solid var(--line); }
.t td { padding: 10px 6px; border-bottom: 1px solid var(--line); vertical-align: middle; }
.t th, .t td { text-align: left; white-space: nowrap; }
.t td:first-child, .t td:nth-child(2) { white-space: normal; overflow-wrap: anywhere; }
.t tbody tr:last-child td { border-bottom: 0; }
.actcell { text-align: right; }
.acts { display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }
.sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
.btn:not(:disabled):hover { background: var(--ac); border-color: var(--ac); color: #fff; }
.btn.down:not(:disabled):hover { background: var(--bad); border-color: var(--bad); }
.chip.ac { color: var(--ac2); }
@media (max-width: 760px) {
  .grid3 { grid-template-columns: 1fr; }
  .t thead { display: none; } .t, .t tbody, .t tr, .t td { display: block; }
  .t tr { border: 1px solid var(--line); border-radius: 12px; padding: 8px 12px; margin-bottom: 10px; }
  .t td { border: 0; padding: 4px 0; display: flex; justify-content: space-between; gap: 10px; align-items: center; }
  .t td[data-l]::before { content: attr(data-l); color: var(--mu); font-size: 12px; }
  .t td { white-space: normal; text-align: left; }
  .t td.actcell { display: block; padding-top: 8px; }
  .acts { justify-content: flex-start; }
  .acts .btn { min-height: 40px; }
  .t select { min-height: 40px; }
}
</style>
