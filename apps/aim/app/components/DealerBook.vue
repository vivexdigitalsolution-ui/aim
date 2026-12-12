<template>
  <div>
    <div class="row wrap" style="gap: 8px; margin-bottom: 8px">
      <input v-model="q" class="sinput" placeholder="Search dealer, company, phone, email" />
      <span class="grow" />
      <button class="btn addbtn" @click="openNew">+ Add dealer</button>
    </div>
    <p class="muted small" style="margin: 0 0 12px; max-width: 760px">One dealer is one name. A dealer can have several AP companies: each has its own registration number, address and contact, and the invoice is made out to the one you pick. A dealer who orders by phone or WhatsApp is listed here too and can be invited to log in later.</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>

    <div class="list">
      <div v-for="d in shown" :key="d.id" class="card item" tabindex="0" @click="open(d)" @keydown.enter="open(d)">
        <div class="grow">
          <b>{{ d.name }}</b>
          <div class="small muted">{{ [d.phone, d.whatsapp ? 'WhatsApp ' + d.whatsapp : null, d.email].filter(Boolean).join(' · ') || 'No contact yet' }}</div>
          <div class="small" style="margin-top: 4px">
            <template v-if="companiesOf(d).length"><span v-for="c in companiesOf(d)" :key="c.id" class="chip" :class="{ off: !c.active }">{{ c.name }}</span></template>
            <span v-else class="muted">{{ d.profile_id ? 'No company added: invoices use the login’s own company details' : 'No company yet' }}</span>
          </div>
        </div>
        <span class="chip" :class="d.profile_id ? 'ok' : 'warn'">{{ d.profile_id ? 'has login' : 'no login yet' }}</span>
      </div>
      <div v-if="!shown.length" class="card muted">{{ loading ? 'Loading ...' : 'No dealer here.' }}</div>
    </div>

    <div v-if="sel" class="overlay" @click.self="sel = null">
      <div class="dialog">
        <div class="row"><h2>{{ sel.id ? sel.name : 'New dealer' }}</h2><button class="btn ghost sm" @click="sel = null">Close</button></div>
        <div class="grid2">
          <label class="f" style="grid-column: 1 / -1">Dealer name *<input v-model="sel.name" /></label>
          <label class="f">Phone<input v-model="sel.phone" /></label>
          <label class="f">WhatsApp<input v-model="sel.whatsapp" /></label>
          <label class="f" style="grid-column: 1 / -1">Email<input v-model="sel.email" type="email" /></label>
          <label class="f" style="grid-column: 1 / -1">Internal notes (never shown to the dealer)<textarea v-model="sel.notes" rows="2" /></label>
        </div>
        <div v-if="sel.id && sel.profile_id" class="small muted">This dealer has a login. Their own company details are in AP holders.</div>
        <div v-else-if="sel.id" class="small muted">No login yet. When they should log in, add them in AP holders with the same name.</div>
        <div v-if="msg" class="okmsg">{{ msg }}</div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start">
          <button class="btn" :disabled="busy || !String(sel.name || '').trim()" @click="saveDealer">{{ sel.id ? 'Save dealer' : 'Add dealer' }}</button>
          <button v-if="sel.id && !sel.profile_id" class="btn ghost down" :disabled="busy" @click="removeDealer">Remove dealer</button>
        </div>

        <div v-if="sel.id" class="cos">
          <h2 style="font-size: 14px">AP companies</h2>
          <p class="muted small" style="margin: 2px 0 8px">The invoice names one of these. A dealer with a single company gets it automatically; with several, you pick when you issue the invoice.</p>
          <div v-for="c in companiesOf(sel)" :key="c.id" class="co">
            <div class="grow">
              <b>{{ c.name }}</b><span v-if="!c.active" class="chip off" style="margin-left: 6px">hidden</span>
              <div class="small muted">{{ [c.reg_no ? 'Reg. ' + c.reg_no : null, c.address].filter(Boolean).join(' · ') }}</div>
              <div class="small muted">{{ [c.attn ? 'ATTN ' + c.attn : null, c.phone, c.email].filter(Boolean).join(' · ') }}</div>
            </div>
            <button class="btn ghost sm" @click="editCo(c)">Edit</button>
          </div>
          <div v-if="!companiesOf(sel).length" class="muted small">None yet.</div>

          <div v-if="co" class="coform">
            <h3 style="font-size: 13px; margin: 0">{{ co.id ? 'Edit company' : 'New company' }}</h3>
            <div class="grid2">
              <label class="f" style="grid-column: 1 / -1">Company name *<input v-model="co.name" /></label>
              <label class="f">Registration no.<input v-model="co.reg_no" /></label>
              <label class="f">ATTN (contact person)<input v-model="co.attn" /></label>
              <label class="f" style="grid-column: 1 / -1">Address<textarea v-model="co.address" rows="2" /></label>
              <label class="f">Email<input v-model="co.email" type="email" /></label>
              <label class="f">Tel<input v-model="co.phone" /></label>
            </div>
            <label v-if="co.id" class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="co.active" type="checkbox" style="width: auto; height: auto" /> Offer this company on invoices</label>
            <div v-if="coErr" class="err">{{ coErr }}</div>
            <div class="row wrap" style="gap: 8px; justify-content: flex-start">
              <button class="btn" :disabled="busy || !String(co.name || '').trim()" @click="saveCo">Save company</button>
              <button class="btn ghost" @click="co = null">Cancel</button>
              <button v-if="co.id" class="btn ghost down" :disabled="busy" @click="removeCo">Remove</button>
            </div>
          </div>
          <button v-else class="btn ghost sm" style="margin-top: 8px" @click="newCo">+ Add a company</button>
        </div>
        <p v-else class="muted small">Save the dealer first, then add its companies.</p>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const dealers = ref<any[]>([]), loading = ref(true), err = ref(''), q = ref(''), busy = ref(false), msg = ref('')
const sel = ref<any>(null), co = ref<any>(null), coErr = ref('')

const companiesOf = (d: any): any[] => [...(d?.dealer_companies || [])].sort((a, b) => String(a.name).localeCompare(String(b.name)))
const shown = computed(() => {
  const s = q.value.trim().toLowerCase()
  if (!s) return dealers.value
  return dealers.value.filter((d) => [d.name, d.phone, d.whatsapp, d.email, ...companiesOf(d).flatMap((c) => [c.name, c.reg_no, c.email, c.phone])].some((v) => String(v || '').toLowerCase().includes(s)))
})

async function load(keep?: string) {
  const r = await db.from('dealers').select('*, dealer_companies(*)').order('name').limit(2000)
  loading.value = false
  if (r.error) { err.value = /relation .* does not exist|schema cache/.test(r.error.message) ? 'Run database file 99 first.' : r.error.message; return }
  err.value = ''
  // every login got a dealer record: the ones whose login is a staff account are not dealers and are left out
  const rows: any[] = r.data || [], ids = rows.map((d) => d.profile_id).filter(Boolean)
  const roles = ids.length ? await db.from('profiles').select('id,role').in('id', ids) : { data: [] as any[], error: null }
  const staffIds = new Set(((roles.data as any[]) || []).filter((p) => ['admin', 'staff', 'manager', 'accounts', 'marketing', 'japan'].includes(p.role)).map((p) => p.id))
  dealers.value = rows.filter((d) => !staffIds.has(d.profile_id))
  if (keep) { const d = dealers.value.find((x) => x.id === keep); if (d) sel.value = { ...d } }
}
function open(d: any) { sel.value = { ...d }; co.value = null; coErr.value = ''; msg.value = '' }
function openNew() { sel.value = { id: null, name: '', phone: '', whatsapp: '', email: '', notes: '', profile_id: null }; co.value = null; coErr.value = ''; msg.value = '' }

async function saveDealer() {
  busy.value = true; msg.value = ''; err.value = ''
  const v = sel.value
  const r = await db.rpc('dealer_save', { p: { id: v.id, name: v.name, phone: v.phone, whatsapp: v.whatsapp, email: v.email, notes: v.notes } })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  await load(r.data as string)
  msg.value = 'Saved.'
}
async function removeDealer() {
  if (!await askYes(`Remove ${sel.value.name}? This cannot be undone.`, { title: 'Remove dealer', ok: 'Remove', cancel: 'Keep', danger: true })) return
  busy.value = true; err.value = ''
  const r = await db.rpc('dealer_remove', { p_id: sel.value.id })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  sel.value = null
  await load()
}

const blankCo = () => ({ id: null, name: '', reg_no: '', address: '', attn: '', email: '', phone: '', active: true })
function newCo() { co.value = blankCo(); coErr.value = '' }
function editCo(c: any) { co.value = { ...c }; coErr.value = '' }
async function saveCo() {
  busy.value = true; coErr.value = ''
  const v = co.value
  const r = await db.rpc('dealer_company_save', { p: { id: v.id, dealer_id: sel.value.id, name: v.name, reg_no: v.reg_no, address: v.address, attn: v.attn, email: v.email, phone: v.phone, active: v.active !== false } })
  busy.value = false
  if (r.error) { coErr.value = r.error.message; return }
  co.value = null
  await load(sel.value.id)
}
async function removeCo() {
  if (!await askYes(`Remove ${co.value.name}? If an invoice already uses it, hide it instead.`, { title: 'Remove company', ok: 'Remove', cancel: 'Keep', danger: true })) return
  busy.value = true; coErr.value = ''
  const r = await db.rpc('dealer_company_remove', { p_id: co.value.id })
  busy.value = false
  if (r.error) { coErr.value = r.error.message; return }
  co.value = null
  await load(sel.value.id)
}
onMounted(() => load())
</script>

<style scoped>
.list { display: grid; gap: 8px; }
.item { display: flex; gap: 12px; align-items: flex-start; cursor: pointer; }
.item:hover { border-color: var(--ac); }
.item .chip { flex: none; }
.chip.off { opacity: .55; }
.item .small .chip { margin: 2px 4px 0 0; }
.sinput { width: 280px; max-width: 100%; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .f input, .f select, .f textarea { width: 100%; }
textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
.overlay { position: fixed; inset: 0; background: rgba(0, 0, 0, .6); display: grid; place-items: center; z-index: 20; padding: 16px; overflow: auto; }
.dialog { background: var(--s1); border: 1px solid var(--line); border-radius: var(--r); padding: 20px; width: 100%; max-width: 680px; display: grid; grid-template-columns: minmax(0, 1fr); gap: 14px; max-height: calc(100vh - 32px); overflow: auto; }
.cos { border-top: 1px solid var(--line); padding-top: 12px; }
.co { display: flex; gap: 10px; align-items: flex-start; padding: 8px 0; border-top: 1px solid var(--line); }
.coform { display: grid; gap: 10px; margin-top: 10px; border: 1px solid var(--line); border-radius: 10px; padding: 12px; }
.down { color: var(--bad); }
@media (max-width: 640px) { .grid2 { grid-template-columns: 1fr; } .sinput { width: 100% !important; flex: 1 1 100%; } .addbtn { width: 100%; } .item { flex-wrap: wrap; } }
</style>
