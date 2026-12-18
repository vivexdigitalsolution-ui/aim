<template>
  <div class="db-over" @click.self="$emit('close')">
    <div class="db-dialog">
      <div class="db-top"><h2 class="db-title">{{ dealer.id ? dealer.name : 'New dealer' }}</h2><button class="btn ghost sm" @click="$emit('close')">Close</button></div>
      <div class="db-grid">
        <label class="db-f db-wide">Dealer name *<input v-model="v.name" /></label>
        <label class="db-f">Phone<input v-model="v.phone" /></label>
        <label class="db-f">WhatsApp<input v-model="v.whatsapp" /></label>
        <label class="db-f db-wide">Email<input v-model="v.email" type="email" /></label>
        <label class="db-f db-wide">Internal notes (never shown to the dealer)<textarea v-model="v.notes" rows="2" /></label>
      </div>
      <div v-if="err" class="err">{{ err }}</div>
      <div v-if="msg" class="okmsg">{{ msg }}</div>
      <div class="db-btns">
        <button class="btn" :disabled="busy || !String(v.name || '').trim()" @click="saveDealer">{{ v.id ? 'Save dealer' : 'Add dealer' }}</button>
        <button v-if="v.id" class="btn ghost db-down" :disabled="busy" @click="removeDealer">Remove dealer</button>
      </div>

      <div v-if="v.id" class="db-invite">
        <h2 class="db-h">Login</h2>
        <p class="small muted db-p">No login yet. Send an invitation: they get an email, choose their own password and sign in. Everything on this page stays with them.</p>
        <div class="db-btns">
          <label v-if="versioned" class="db-f db-ver">Version<select v-model="version"><option value="aim">AIM</option><option value="partner">Partner (white)</option></select></label>
          <button class="btn" :disabled="busy || !String(dealer.email || '').trim() || emailChanged" @click="invite">Send invitation</button>
        </div>
        <p v-if="!String(dealer.email || '').trim()" class="small muted db-p">Type the dealer's email and save it first.</p>
        <p v-else-if="emailChanged" class="small muted db-p">Save the dealer first: the invitation goes to the saved email, {{ dealer.email }}.</p>
        <div v-if="inviteErr" class="err">{{ inviteErr }}</div>
        <div v-if="inviteOk" class="okmsg">{{ inviteOk }}</div>
      </div>

      <DealerParts v-if="v.id" :dealer-id="v.id" />
      <p v-else class="muted small">Save the dealer first, then add its companies, address and terms.</p>
    </div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ dealer: any; versioned?: boolean }>()
const emit = defineEmits<{ close: []; changed: [id?: string] }>()
const db = useDb()
const v = reactive<any>({ ...props.dealer })
const busy = ref(false), err = ref(''), msg = ref(''), inviteErr = ref(''), inviteOk = ref(''), version = ref('aim')
const emailChanged = computed(() => String(v.email || '').trim().toLowerCase() !== String(props.dealer.email || '').trim().toLowerCase())

async function saveDealer() {
  busy.value = true; msg.value = ''; err.value = ''
  const r = await db.rpc('dealer_save', { p: { id: v.id, name: v.name, phone: v.phone, whatsapp: v.whatsapp, email: v.email, notes: v.notes } })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  if (!v.id) v.id = r.data as string
  Object.assign(props.dealer, { id: v.id, name: v.name, phone: v.phone, whatsapp: v.whatsapp, email: v.email, notes: v.notes })
  msg.value = 'Saved.'
  emit('changed', v.id)
}
async function removeDealer() {
  if (!await askYes(`Remove ${v.name}? This cannot be undone.`, { title: 'Remove dealer', ok: 'Remove', cancel: 'Keep', danger: true })) return
  busy.value = true; err.value = ''
  const r = await db.rpc('dealer_remove', { p_id: v.id })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  emit('changed'); emit('close')
}
async function invite() {
  busy.value = true; inviteErr.value = ''; inviteOk.value = ''
  try {
    const { data, error } = await db.functions.invoke('create-user', { body: {
      email: props.dealer.email, role: 'ap_holder', company_name: props.dealer.name, contact_name: '', phone: props.dealer.phone || '', whatsapp: props.dealer.whatsapp || '',
      bid_limit_jpy: 0, fee_rule_id: '', app_version: version.value,
      redirect_to: outsiderUrl(version.value) + '/reset',      // a dealer chooses the password on the dealers' site
    } })
    if (error) { let m = error.message; try { const b = await (error as any).context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } throw new Error(m) }
    if (data?.error) throw new Error(data.error)
    inviteOk.value = `Invitation sent to ${data.email}. When they open it and choose a password they are a dealer with a login.`
    emit('changed', v.id)
  } catch (e: any) { inviteErr.value = e.message } finally { busy.value = false }
}
</script>

<style scoped>
.db-over { position: fixed; inset: 0; background: rgba(0, 0, 0, .6); display: grid; place-items: center; z-index: 20; padding: 16px; overflow: auto; }
.db-dialog { background: var(--s1); border: 1px solid var(--line); border-radius: var(--r); padding: 20px; width: 100%; max-width: 680px; display: grid; grid-template-columns: minmax(0, 1fr); gap: 14px; max-height: calc(100vh - 32px); overflow: auto; }
.db-top { display: flex; justify-content: space-between; align-items: center; gap: 10px; }
.db-title { margin: 0; }
.db-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.db-wide { grid-column: 1 / -1; }
.db-f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .db-f input, .db-f select, .db-f textarea { width: 100%; }
.db-f textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
.db-btns { display: flex; flex-wrap: wrap; gap: 8px; align-items: flex-end; }
.db-down { color: var(--bad); }
.db-invite { border-top: 1px solid var(--line); padding-top: 12px; display: grid; gap: 8px; }
.db-h { font-size: 14px; margin: 0; } .db-p { margin: 0; }
.db-ver { min-width: 150px; }
@media (max-width: 640px) { .db-grid { grid-template-columns: 1fr; } .db-dialog { padding: 14px; } }
</style>
