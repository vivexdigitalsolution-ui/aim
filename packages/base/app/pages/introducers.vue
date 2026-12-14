<template>
  <div class="om">
    <div class="omhead">
      <div><h1>Introducers</h1><p class="sub">Applications, referred buyers and walk-ins. One level only.</p></div>
      <button type="button" class="btn omb" @click="adding = !adding">+ Walk-in with an introducer</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <form v-if="adding" class="card" aria-label="Add a walk-in" @submit.prevent="add">
        <h2>Walk-in who names an introducer</h2>
        <p class="muted small">Send them the link: the introducer counts only after they press yes. Do this before making their order.</p>
        <div class="omgrid">
          <label class="f">Introducer<select v-model="w.introducer" required><option value="">choose</option><option v-for="p in approved" :key="p.id" :value="p.id">{{ p.name }} ({{ p.code }})</option></select></label>
          <label class="f">Buyer's name<input v-model="w.name" required /></label>
          <label class="f">Phone (WhatsApp)<input v-model="w.phone" inputmode="tel" required /></label>
          <label class="f">Car they want<input v-model="w.wants" /></label>
        </div>
        <button class="btn omb" :disabled="busy">Add and get the confirm link</button>
      </form>

      <div v-if="pending.length" class="card" aria-label="Waiting for approval">
        <h2>Waiting for approval ({{ pending.length }})</h2>
        <div v-for="p in pending" :key="p.id" class="omline">
          <span><b>{{ p.name }}</b> <span class="muted small">{{ ROLE[p.role] || p.role }}<template v-if="p.company"> · {{ p.company }}</template> · {{ p.email }}</span>
            <template v-if="d.admin"><br /><span class="small">IC {{ p.ic_no }} · {{ p.bank }}</span></template></span>
          <span v-if="d.admin" class="omrow">
            <button type="button" class="btn ghost sm omb" @click="viewIc(p)">View IC</button>
            <button type="button" class="btn sm omb" :disabled="busy" @click="decide(p, 'approve')">Approve</button>
            <button type="button" class="btn ghost sm omb" :disabled="busy" @click="decide(p, 'refuse')">Refuse</button>
          </span>
          <span v-else class="muted small">an admin approves</span>
        </div>
      </div>

      <div class="card" aria-label="Referred buyers">
        <h2>Referred buyers</h2>
        <p v-if="!d.buyers.length" class="muted small">None yet.</p>
        <div v-for="b in d.buyers" :key="b.id" class="omline">
          <span><b>{{ b.name }}</b> <span class="muted small">{{ b.phone }}<template v-if="b.wants"> · {{ b.wants }}</template></span><br />
            <span class="muted small">through {{ b.introducer }} · {{ SRC[b.source] }}</span>
            <span v-if="b.flag" class="chip warn">Check: {{ b.flag }}</span></span>
          <span class="omrow">
            <span class="chip" :class="state(b).cls">{{ state(b).label }}</span>
            <template v-if="b.token"><a v-if="wa(b)" class="btn sm omb" :href="wa(b)" target="_blank" rel="noopener">Send confirm link</a><button type="button" class="btn ghost sm omb" @click="copy(confirmLink(b))">Copy link</button></template>
          </span>
        </div>
      </div>

      <div class="card" aria-label="Introducers">
        <h2>Introducers</h2>
        <p v-if="!others.length" class="muted small">None yet.</p>
        <div v-for="p in others" :key="p.id" class="omline">
          <span><b>{{ p.name }}</b> <span class="muted small">{{ ROLE[p.role] || p.role }}<template v-if="p.company"> · {{ p.company }}</template></span><br />
            <span class="muted small"><template v-if="p.code">code {{ p.code }} · </template>{{ p.buyers }} buyer(s) counting now</span></span>
          <span class="omrow"><span class="chip" :class="p.status === 'approved' ? 'ok' : 'bad'">{{ p.status }}</span>
            <template v-if="d.admin"><button v-if="p.status === 'approved'" type="button" class="btn ghost sm omb" :disabled="busy" @click="decide(p, 'suspend')">Suspend</button>
              <button v-else-if="p.status === 'suspended'" type="button" class="btn ghost sm omb" :disabled="busy" @click="decide(p, 'approve')">Reactivate</button></template></span>
        </div>
      </div>

      <details v-if="d.admin" class="card omdet">
        <summary>Introducer terms (what applicants accept)</summary>
        <p class="muted small">A plain summary of the agreed rules. Have a lawyer check the wording. People who already accepted keep their copy.</p>
        <label class="f">Terms<textarea v-model="terms" rows="14" /></label>
        <button type="button" class="btn omb" style="margin-top: 8px" :disabled="busy || terms === d.terms" @click="run('intro_terms_save', { p_terms: terms }, 'Terms saved')">Save terms</button>
      </details>
    </template>
  </div>
</template>

<script setup lang="ts">
import { fileBlob } from '../utils/fileStore'
const db = useDb()
const d = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false), adding = ref(false), terms = ref('')
const w = reactive({ introducer: '', name: '', phone: '', wants: '' })
const ROLE: Record<string, string> = { ap_holder: 'Dealer', customer: 'Customer', staff: 'Staff', admin: 'Admin' }
const SRC: Record<string, string> = { registration: 'registered with the code', link: 'walk-in form', staff: 'added by staff' }
const pending = computed(() => (d.value?.people || []).filter((p: any) => p.status === 'pending'))
const others = computed(() => (d.value?.people || []).filter((p: any) => p.status !== 'pending'))
const approved = computed(() => others.value.filter((p: any) => p.status === 'approved'))
const state = (b: any) => b.status === 'lead' ? { label: 'Waiting for their yes', cls: 'warn' } : b.status === 'rejected' ? { label: 'Said no', cls: '' }
  : b.status === 'existing' ? { label: 'Already ours: cannot be claimed', cls: 'bad' } : b.until < d.value.today ? { label: 'Period ended ' + omDay(b.until), cls: '' }
    : { label: 'Counts until ' + omDay(b.until) + (b.orders ? ` · ${b.orders} order(s)` : ''), cls: 'ok' }
const confirmLink = (b: any) => `${outsiderUrl()}/confirm-intro/${b.token}`
const wa = (b: any) => { const n = String(b.phone || '').replace(/\D/g, '').replace(/^0/, '60'); return n.length < 9 ? '' : `https://wa.me/${n}?text=` + encodeURIComponent(`Hello ${b.name}, please confirm who introduced you to us: ${confirmLink(b)}`) }
async function copy(t: string) { try { await navigator.clipboard.writeText(t); msg.value = 'Link copied' } catch { msg.value = t } }
async function viewIc(p: any) {
  const win = window.open('', '_blank')
  const blob = await fileBlob(db, 'introducer-ids/' + p.ic_path).catch(() => null)
  if (!blob) { win?.close(); err.value = 'The IC photo cannot be opened'; return }
  const url = URL.createObjectURL(blob); setTimeout(() => URL.revokeObjectURL(url), 120_000)
  if (win) win.location.href = url; else window.location.href = url
}
async function load() { const { data, error } = await db.rpc('intro_admin'); if (error) throw error; d.value = data; terms.value = d.value.terms || '' }
async function run(fn: string, args: Record<string, unknown>, done: string) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  if (error) { err.value = error.message; window.scrollTo?.(0, 0); return false }
  msg.value = done; await load().catch((e) => { err.value = e.message }); return true
}
async function decide(p: any, action: string) {
  let note: string | null = null
  const verb = action.charAt(0).toUpperCase() + action.slice(1)
  if (action !== 'approve') { note = await askText(`Why ${action} ${p.name}?`, { title: `${verb} introducer`, ok: verb, danger: true }); if (!note) return }
  else if (!(await askYes(`Approve ${p.name} as an introducer?`, { title: 'Approve introducer', ok: 'Approve' }))) return
  run('intro_decide', { p_profile: p.id, p_action: action, p_note: note }, action === 'approve' ? 'Approved' : 'Saved')
}
async function add() {
  if (await run('referral_staff_add', { p: { ...w } }, 'Added. Send them the confirm link below.')) { Object.assign(w, { name: '', phone: '', wants: '' }); adding.value = false }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = commMissing(e) ? 'To start the introducer programme, run supabase/migrations/84_introducers.sql in the Supabase SQL Editor.' : e.message } finally { loading.value = false } })
</script>
