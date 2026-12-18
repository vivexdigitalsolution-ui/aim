<template>
  <div class="ds-box">
    <h2 class="ds-h">Send documents and accessories to</h2>
    <p class="muted small ds-note">Where the original documents and the accessories go, and by which courier. Keep several if the dealer uses more than one address; the default one is used first.</p>
    <div v-if="err" class="err">{{ err }}</div>
    <div v-for="a in list" :key="a.id" class="ds-row">
      <div class="ds-grow">
        <b>{{ a.company }}</b>
        <span class="chip ds-chip">{{ a.courier }}</span><span v-if="a.is_default" class="chip ok ds-chip">Default</span><span v-if="!a.active" class="chip ds-chip ds-off">not used</span>
        <div class="small muted">{{ a.address }}</div>
        <div class="small muted">{{ [a.attn ? 'ATTN ' + a.attn : null, a.phone, a.email].filter(Boolean).join(' · ') }}</div>
      </div>
      <button class="btn ghost sm" @click="edit(a)">Edit</button>
    </div>
    <div v-if="!list.length && loaded" class="muted small">None yet.</div>

    <div v-if="f" class="ds-form">
      <h3 class="ds-h3">{{ f.id ? 'Edit address' : 'New address' }}</h3>
      <div class="ds-grid">
        <label class="ds-f ds-wide">Company *<input v-model="f.company" /></label>
        <label class="ds-f ds-wide">Address<textarea v-model="f.address" rows="3" /></label>
        <label class="ds-f">ATTN (contact person)<input v-model="f.attn" /></label>
        <label class="ds-f">Phone<input v-model="f.phone" /></label>
        <label class="ds-f">Email<input v-model="f.email" type="email" /></label>
        <label class="ds-f">Courier<select v-model="f.courier"><option value="DHL">DHL</option><option value="EMS">EMS</option></select></label>
      </div>
      <label class="ds-check small"><input v-model="f.is_default" type="checkbox" /> This is the default address</label>
      <label v-if="f.id" class="ds-check small"><input v-model="f.active" type="checkbox" /> Still in use</label>
      <div class="ds-btns">
        <button class="btn" :disabled="busy || !String(f.company || '').trim()" @click="save">Save address</button>
        <button class="btn ghost" @click="f = null">Cancel</button>
        <button v-if="f.id" class="btn ghost ds-down" :disabled="busy" @click="remove">Remove</button>
      </div>
    </div>
    <button v-else class="btn ghost sm ds-add" @click="start">+ Add an address</button>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ dealerId: string }>()
const db = useDb()
const list = ref<any[]>([]), loaded = ref(false), f = ref<any>(null), err = ref(''), busy = ref(false)
async function load() {
  const r = await db.from('dealer_ship_to').select('*').eq('dealer_id', props.dealerId).order('is_default', { ascending: false }).order('created_at')
  loaded.value = true
  if (r.error) { err.value = /relation .* does not exist|schema cache/.test(r.error.message) ? 'Run supabase/migrations/166_dealer_terms_ship_to_invite.sql in the Supabase SQL Editor first.' : r.error.message; return }
  err.value = ''; list.value = r.data || []
}
const start = () => { err.value = ''; f.value = { id: null, company: '', address: '', attn: '', phone: '', email: '', courier: 'DHL', is_default: !list.value.length, active: true } }
const edit = (a: any) => { err.value = ''; f.value = { ...a } }
async function save() {
  busy.value = true; err.value = ''
  const v = f.value
  const r = await db.rpc('dealer_ship_to_save', { p: { id: v.id, dealer_id: props.dealerId, company: v.company, address: v.address, attn: v.attn, phone: v.phone, email: v.email, courier: v.courier, is_default: !!v.is_default, active: v.active !== false } })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  f.value = null; await load()
}
async function remove() {
  if (!await askYes(`Remove the address of ${f.value.company}?`, { title: 'Remove address', ok: 'Remove', cancel: 'Keep', danger: true })) return
  busy.value = true; err.value = ''
  const r = await db.rpc('dealer_ship_to_remove', { p_id: f.value.id })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  f.value = null; await load()
}
watch(() => props.dealerId, load)
onMounted(load)
</script>

<style scoped>
.ds-box { border-top: 1px solid var(--line); padding-top: 12px; }
.ds-h { font-size: 14px; margin: 0; } .ds-h3 { font-size: 13px; margin: 0; }
.ds-note { margin: 2px 0 8px; }
.ds-row { display: flex; gap: 10px; align-items: flex-start; padding: 8px 0; border-top: 1px solid var(--line); }
.ds-grow { flex: 1 1 auto; min-width: 0; }
.ds-chip { margin-left: 6px; } .ds-off { opacity: .55; }
.ds-form { display: grid; gap: 10px; margin-top: 10px; border: 1px solid var(--line); border-radius: 10px; padding: 12px; }
.ds-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.ds-wide { grid-column: 1 / -1; }
.ds-f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .ds-f input, .ds-f select, .ds-f textarea { width: 100%; }
.ds-f textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
.ds-check { display: flex; align-items: center; gap: 8px; } .ds-check input { width: auto; height: auto; }
.ds-btns { display: flex; flex-wrap: wrap; gap: 8px; }
.ds-down { color: var(--bad); }
.ds-add { margin-top: 8px; }
@media (max-width: 640px) { .ds-grid { grid-template-columns: 1fr; } }
</style>
