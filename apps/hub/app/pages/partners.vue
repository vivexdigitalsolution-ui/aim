<template>
  <div class="om" style="max-width: 1100px">
    <h1>Distributors &amp; marketing agents</h1>
    <p class="sub">Marketing people (ours) and distributors (partner companies) who bring dealers to AIM and Lite. They never open the hub. A dealer who signs up through their link is theirs for {{ d?.months ?? 2 }} months; each car earns {{ commRM(d?.fee) }}, set in <NuxtLink to="/commission">Commission setup</NuxtLink>.</p>

    <div v-if="!isAdmin" class="card" role="alert">Only an admin can manage partners.</div>
    <template v-else>
      <div v-if="err" class="err" role="alert" style="margin-bottom: 12px">{{ err }}</div>
      <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>

      <div v-if="co" class="card cobar" aria-label="Our company">
        <div class="coname"><span class="muted small">Our company, shown to partners</span><b>{{ co.name }}</b><span v-if="co.name_ja" class="muted small">{{ co.name_ja }}</span></div>
        <div class="muted small coline">{{ [co.address, co.tel, co.email, co.website].filter(Boolean).join(' · ') || 'No address or contact filled in yet.' }}</div>
        <NuxtLink to="/company" class="btn ghost sm">Company profile</NuxtLink>
      </div>

      <div class="tools">
        <form class="card" aria-label="Find an account" novalidate @submit.prevent="find">
          <h2>Find an existing account</h2>
          <p class="muted small">Someone who already has a login, for example a dealer, can be made a marketing person or a distributor, or have the login deleted.</p>
          <div class="line"><label class="f">Email<input v-model="q" type="email" autocomplete="off" placeholder="name@example.com" @input="notFound = false" /></label><button class="btn pri" :disabled="busy || !q.trim()">Find</button></div>
          <p v-if="notFound" class="muted small" role="status" style="margin: 0">No account with that email.</p>
        </form>
        <form class="card" aria-label="Add a distributor" novalidate @submit.prevent="add('distributor')">
          <h2>Add a distributor</h2>
          <div class="fields">
            <label class="f">Company name<input v-model="dn.company" autocomplete="off" /></label>
            <label class="f">Owner's name<input v-model="dn.name" autocomplete="off" /></label>
            <label class="f wide">Owner's email<input v-model="dn.email" type="email" autocomplete="off" /></label>
          </div>
          <button class="btn pri" :disabled="busy">Send invitation</button>
        </form>
        <form class="card" aria-label="Add a marketing person" novalidate @submit.prevent="add('marketing')">
          <h2>Add a marketing person</h2>
          <div class="fields">
            <label class="f">Name<input v-model="mn.name" autocomplete="off" /></label>
            <label class="f">Email<input v-model="mn.email" type="email" autocomplete="off" /></label>
            <label class="f wide">Works for<select v-model="mn.under"><option value="">{{ coName }}</option><option v-for="x in d?.distributors || []" :key="x.id" :value="x.id">{{ x.name }}</option></select></label>
          </div>
          <button class="btn pri" :disabled="busy">Send invitation</button>
        </form>
      </div>

      <div class="card" aria-label="Distributors">
        <h2>Distributors <span class="muted small">({{ d?.distributors?.length || 0 }})</span></h2>
        <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
        <p v-else-if="!d?.distributors?.length" class="muted small">None yet.</p>
        <div v-for="x in d?.distributors || []" :key="x.id" class="prow">
          <div class="who"><b>{{ x.name }}</b><span class="muted small">{{ x.email }}</span><span class="chip" :class="x.status === 'active' ? 'ok' : 'warn'">{{ x.status }}</span></div>
          <dl class="stats">
            <div><dt>Owner</dt><dd>{{ x.owner || '—' }}</dd></div><div><dt>Dealers</dt><dd>{{ x.dealers }}</dd></div><div><dt>Team</dt><dd>{{ x.team }}</dd></div>
            <div><dt>Owed (RM)</dt><dd>{{ Number(x.owed).toLocaleString() }}</dd></div><div><dt>Code</dt><dd>{{ x.code }}</dd></div><div><dt>How paid</dt><dd>{{ x.note || '—' }}</dd></div>
          </dl>
          <div class="acts">
            <button type="button" class="btn ghost sm" @click="startEdit(x, 'distributor')">Edit</button>
            <button type="button" class="btn ghost sm" @click="editNote(x)">Note</button>
            <button type="button" class="btn ghost sm" @click="setStatus(x, x.status === 'active' ? 'suspended' : 'active')">{{ x.status === 'active' ? 'Suspend' : 'Reactivate' }}</button>
            <button type="button" class="btn ghost sm bad" @click="remove(x.id, x.name)">Delete</button>
          </div>
        </div>
      </div>

      <div class="card" aria-label="Marketing people">
        <h2>Marketing people <span class="muted small">({{ d?.marketing?.length || 0 }})</span></h2>
        <p v-if="!loading && !d?.marketing?.length" class="muted small">None yet.</p>
        <div v-for="x in d?.marketing || []" :key="x.id" class="prow">
          <div class="who"><b>{{ x.name }}</b><span class="muted small">{{ x.email }}</span><span class="chip" :class="x.status === 'active' ? 'ok' : 'warn'">{{ x.status }}</span></div>
          <dl class="stats">
            <div><dt>Works for</dt><dd>{{ x.under_name || coName }}</dd></div><div><dt>Dealers</dt><dd>{{ x.dealers }}</dd></div><div><dt>Waiting</dt><dd>{{ x.leads }}</dd></div>
            <div><dt>Owed (RM)</dt><dd>{{ x.under ? 'paid to company' : Number(x.owed).toLocaleString() }}</dd></div><div><dt>Code</dt><dd>{{ x.code }}</dd></div><div><dt>How paid</dt><dd>{{ x.note || '—' }}</dd></div>
          </dl>
          <div class="acts">
            <button type="button" class="btn ghost sm" @click="startEdit(x, 'marketing')">Edit</button>
            <button type="button" class="btn ghost sm" @click="editNote(x)">Note</button>
            <button type="button" class="btn ghost sm" @click="setStatus(x, x.status === 'active' ? 'suspended' : 'active')">{{ x.status === 'active' ? 'Suspend' : 'Reactivate' }}</button>
            <button type="button" class="btn ghost sm bad" @click="remove(x.id, x.name)">Delete</button>
          </div>
        </div>
        <p class="muted small" style="margin: 10px 0 0">Owed is commission earned or approved but not yet paid. Approve and pay it in Commission, as for introducers.</p>
      </div>
    </template>

    <ModalBox v-if="ed" :title="`Edit ${ed.kind === 'distributor' ? 'distributor' : 'marketing person'}`" label="Edit details" @close="ed = null">
      <form novalidate @submit.prevent="saveEdit">
        <p class="muted small" style="margin: 0 0 12px">{{ ed.email }}. The email is the sign-in and cannot be changed here.</p>
        <div class="fields">
          <label v-if="ed.kind === 'distributor'" class="f wide">Company name<input v-model="ed.company_name" autocomplete="off" /></label>
          <label class="f wide">{{ ed.kind === 'distributor' ? "Owner's name" : 'Name' }}<input v-model="ed.contact_name" autocomplete="off" /></label>
          <label class="f">Phone<input v-model="ed.phone" type="tel" autocomplete="off" /></label>
          <label class="f">WhatsApp<input v-model="ed.whatsapp" type="tel" autocomplete="off" /></label>
          <label class="f wide">Version<select v-model="ed.app_version"><option value="aim">AIM (dark colours)</option><option value="partner">Partner (white colours)</option></select></label>
          <label v-if="ed.kind === 'marketing'" class="f wide">Works for<select v-model="ed.under"><option value="">{{ coName }}</option><option v-for="x in d?.distributors || []" :key="x.id" :value="x.id">{{ x.name }}</option></select></label>
        </div>
        <div v-if="err" class="err" role="alert" style="margin: 0 0 12px">{{ err }}</div>
        <div class="mbrow"><button type="button" class="btn ghost" @click="ed = null">Cancel</button><button class="btn pri" :disabled="busy">Save changes</button></div>
      </form>
    </ModalBox>

    <ModalBox v-if="found" :title="found.company_name || found.contact_name || found.email" label="Found account" @close="found = null">
      <div aria-label="Found account">
        <div class="muted small">{{ found.email }}</div>
        <div class="muted small" style="margin-top: 2px">{{ roleName(found.role) }} · {{ found.status }}<template v-if="found.contact_name && found.company_name"> · {{ found.contact_name }}</template><template v-if="found.phone"> · {{ found.phone }}</template> · {{ found.bids }} bid(s), {{ found.orders }} order(s)</div>
        <template v-if="found.staff"><p class="small" style="margin: 14px 0 0">This is a staff account. Manage it in <NuxtLink to="/staff" @click="found = null">Staff accounts</NuxtLink>.</p></template>
        <template v-else>
          <div class="fields" style="margin-top: 14px">
            <label class="f" :class="{ wide: mv.role !== 'marketing' }">Make it<select v-model="mv.role"><option value="distributor">A distributor</option><option value="marketing">Our marketing person</option></select></label>
            <label v-if="mv.role === 'marketing'" class="f">Works for<select v-model="mv.under"><option value="">{{ coName }}</option><option v-for="x in d?.distributors || []" :key="x.id" :value="x.id">{{ x.name }}</option></select></label>
          </div>
          <p v-if="found.bids || found.orders" class="muted small" style="margin: 0 0 12px">Its bids and orders stay in our records. As a {{ mv.role }} it can no longer bid as a dealer.</p>
          <div v-if="err" class="err" role="alert" style="margin: 0 0 12px">{{ err }}</div>
          <div class="mbrow"><button type="button" class="btn pri" :disabled="busy" @click="move">Save as {{ mv.role === 'distributor' ? 'distributor' : 'marketing' }}</button></div>
          <div class="danger">
            <div><b>Delete this login</b><div class="muted small">{{ found.delete_blocked || 'The sign-in and the profile are removed for good.' }}</div></div>
            <button type="button" class="btn ghost sm bad" :disabled="busy || !!found.delete_blocked" @click="remove(found.id, found.company_name || found.contact_name || found.email)">Delete this login</button>
          </div>
        </template>
      </div>
    </ModalBox>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin } = useAuth()
const d = ref<any>(null), loading = ref(true), err = ref(''), ok = ref(''), busy = ref(false)
const co = ref<any>(null)
const coName = computed(() => co.value?.name || 'Our company')
const q = ref(''), found = ref<any>(null), notFound = ref(false), mv = reactive({ role: 'distributor', under: '' }), ed = ref<any>(null)
const roleName = (r: string) => ({ ap_holder: 'Dealer (AP holder)', customer: 'Walk-in customer', marketing: 'Marketing person', distributor: 'Distributor' } as Record<string, string>)[r] || r
const dn = reactive({ company: '', name: '', email: '' }), mn = reactive({ name: '', email: '', under: '' })
async function fnError(error: any) { let m = error.message; try { const b = await error.context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } return m }
async function load() {
  db.rpc('company_public').then((r: any) => { if (!r.error) co.value = r.data })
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
    const body: any = { email, role: kind, contact_name: (kind === 'distributor' ? dn.name : mn.name).trim() || null, app_version: 'partner', redirect_to: outsiderUrl('partner') + '/reset' }      // the link opens the dealers' site (white Partner look), never the staff hub behind Cloudflare Access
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
async function find() {
  err.value = ''; ok.value = ''; notFound.value = false; found.value = null
  const { data, error } = await db.rpc('partner_find', { p_email: q.value.trim() })
  if (error) { err.value = commMissing(error) ? 'Run database update 104 first.' : error.message; return }
  if (!data) { notFound.value = true; return }
  found.value = data
  const mine = [...(d.value?.marketing || []), ...(d.value?.distributors || [])].find((x: any) => x.id === data.id)
  mv.role = data.role === 'marketing' ? 'marketing' : 'distributor'; mv.under = mine?.under || ''
  found.value.under = mine?.under || ''
}
async function move() {
  const f = found.value; const who = f.company_name || f.contact_name || f.email
  const what = mv.role === 'distributor' ? 'a distributor' : mv.under ? `a marketing person of ${(d.value?.distributors || []).find((x: any) => x.id === mv.under)?.name}` : 'our marketing person'
  if (!await askYes(`Make ${who} (${f.email}) ${what}? They get the ${mv.role} screens in AIM and Lite and lose their dealer screens. Their invite link is made at once.`, { title: 'Change the role', ok: 'Make it so', cancel: 'Not yet' })) return
  err.value = ''; ok.value = ''; busy.value = true
  const { error } = await db.rpc('partner_move', { p_id: f.id, p_role: mv.role, p_distributor: mv.role === 'marketing' && mv.under ? mv.under : null })
  busy.value = false
  if (error) { err.value = error.message; return }
  ok.value = `${who} is now ${what}.`; found.value = null; q.value = ''
  await load()
}
function startEdit(x: any, kind: 'distributor' | 'marketing') {
  ok.value = ''; err.value = ''
  ed.value = { id: x.id, kind, email: x.email, company_name: x.company_name || '', contact_name: x.contact_name || '', phone: x.phone || '', whatsapp: x.whatsapp || '', under: x.under || '', app_version: x.app_version === 'aim' ? 'aim' : 'partner' }
  nextTick(() => document.querySelector('[aria-label="Edit details"]')?.scrollIntoView?.({ behavior: 'smooth', block: 'center' }))
}
async function saveEdit() {
  const e = ed.value
  if (e.kind === 'distributor' && !e.company_name.trim()) { err.value = 'A distributor needs a company name'; return }
  if (e.kind === 'marketing' && !e.contact_name.trim()) { err.value = 'Type the name'; return }
  if (!await askYes(`Save the new details of ${e.company_name.trim() || e.contact_name.trim()}?`, { title: 'Save changes', ok: 'Save', cancel: 'Not yet' })) return
  err.value = ''; ok.value = ''; busy.value = true
  const p: any = { company_name: e.company_name, contact_name: e.contact_name, phone: e.phone, whatsapp: e.whatsapp, app_version: e.app_version }
  if (e.kind === 'marketing') p.distributor_id = e.under || null
  const { error } = await db.rpc('partner_edit', { p_id: e.id, p })
  busy.value = false
  if (error) { err.value = error.message; return }
  ok.value = 'Details saved.'; ed.value = null
  await load()
}
async function remove(id: string, name: string) {
  if (!await askYes(`Delete the login of ${name} for good? The sign-in and the profile are removed and cannot be brought back. This only works for an account with no bids and no orders.`, { title: 'Delete this login', ok: 'Delete for good', cancel: 'Keep it', danger: true })) return
  err.value = ''; ok.value = ''; busy.value = true
  const { error } = await db.rpc('partner_delete', { p_id: id })
  busy.value = false
  if (error) { err.value = error.message; return }
  ok.value = `${name} was deleted.`; found.value = null; ed.value = null; q.value = ''
  await load()
}
onMounted(async () => { try { await load() } finally { loading.value = false } })
</script>

<style scoped>
.tools { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 14px; margin-bottom: 14px; align-items: start; }
.tools .card { margin-bottom: 0; display: grid; gap: 12px; align-content: start; }
.tools h2, .tools p { margin: 0; }
.fields { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; margin-bottom: 14px; }
.fields .wide { grid-column: 1 / -1; }
.line { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 10px; align-items: end; }
.f { display: grid; gap: 6px; font-size: 13px; color: var(--mu); margin: 0; min-width: 0; }
.f input, .f select { width: 100%; min-height: 44px; }
.tools .btn { min-height: 44px; justify-self: start; }
.line .btn { justify-self: auto; }
.prow { display: grid; grid-template-columns: minmax(180px, 1.1fr) minmax(0, 2.6fr) auto; gap: 14px 18px; align-items: center; padding: 14px 0; border-top: 1px solid var(--line); }
.prow:first-of-type { border-top: 0; }
.who { display: grid; gap: 3px; justify-items: start; min-width: 0; overflow-wrap: anywhere; }
.stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(110px, 1fr)); gap: 10px 14px; margin: 0; }
.stats div { min-width: 0; } .stats dt { color: var(--mu); font-size: 12px; } .stats dd { margin: 2px 0 0; font-size: 14px; overflow-wrap: anywhere; }
.acts { display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }
.bad { color: var(--bad); }
.cobar { display: flex; gap: 8px 18px; align-items: center; flex-wrap: wrap; margin-bottom: 14px; }
.coname { display: grid; gap: 2px; min-width: 0; } .coline { flex: 1 1 260px; min-width: 0; overflow-wrap: anywhere; }
.mbrow { display: flex; gap: 8px; justify-content: flex-end; flex-wrap: wrap; }
.mbrow .btn { min-height: 44px; }
.danger { display: flex; gap: 12px; justify-content: space-between; align-items: center; flex-wrap: wrap; margin-top: 18px; padding-top: 14px; border-top: 1px solid var(--line); }
@media (max-width: 860px) { .prow { grid-template-columns: 1fr; } .acts { justify-content: flex-start; } .acts .btn { min-height: 40px; } }
@media (max-width: 560px) { .fields { grid-template-columns: 1fr; } .line { grid-template-columns: 1fr; } .line .btn { justify-self: start; } .stats { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
</style>
