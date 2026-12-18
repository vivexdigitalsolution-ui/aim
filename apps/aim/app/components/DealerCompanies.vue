<template>
  <div class="dc-box">
    <h2 class="dc-h">AP companies</h2>
    <p class="muted small dc-note">The invoice names one of these. A dealer with a single company gets it automatically; with several, you pick when you issue the invoice.</p>
    <div v-if="err" class="err">{{ err }}</div>
    <div v-for="c in list" :key="c.id" class="dc-row">
      <div class="dc-grow">
        <b>{{ c.name }}</b><span v-if="!c.active" class="chip dc-off">hidden</span>
        <div class="small muted">{{ [c.reg_no ? 'Reg. ' + c.reg_no : null, c.address].filter(Boolean).join(' · ') }}</div>
        <div class="small muted">{{ [c.attn ? 'ATTN ' + c.attn : null, c.phone, c.email].filter(Boolean).join(' · ') }}</div>
      </div>
      <button class="btn ghost sm" @click="edit(c)">Edit</button>
    </div>
    <div v-if="!list.length && loaded" class="muted small">None yet.</div>

    <div v-if="co" class="dc-form">
      <h3 class="dc-h3">{{ co.id ? 'Edit company' : 'New company' }}</h3>
      <div class="dc-grid">
        <label class="dc-f dc-wide">Company name *<input v-model="co.name" /></label>
        <label class="dc-f">Registration no.<input v-model="co.reg_no" /></label>
        <label class="dc-f">ATTN (contact person)<input v-model="co.attn" /></label>
        <label class="dc-f dc-wide">Address<textarea v-model="co.address" rows="2" /></label>
        <label class="dc-f">Email<input v-model="co.email" type="email" /></label>
        <label class="dc-f">Tel<input v-model="co.phone" /></label>
      </div>
      <label v-if="co.id" class="dc-check small"><input v-model="co.active" type="checkbox" /> Offer this company on invoices</label>
      <div class="dc-btns">
        <button class="btn" :disabled="busy || !String(co.name || '').trim()" @click="save">Save company</button>
        <button class="btn ghost" @click="co = null">Cancel</button>
        <button v-if="co.id" class="btn ghost dc-down" :disabled="busy" @click="remove">Remove</button>
      </div>
    </div>
    <button v-else class="btn ghost sm dc-add" @click="co = blank()">+ Add a company</button>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ dealerId: string }>()
const db = useDb()
const list = ref<any[]>([]), loaded = ref(false), co = ref<any>(null), err = ref(''), busy = ref(false)
const blank = () => ({ id: null, name: '', reg_no: '', address: '', attn: '', email: '', phone: '', active: true })
async function load() {
  const r = await db.from('dealer_companies').select('*').eq('dealer_id', props.dealerId).order('name')
  loaded.value = true
  if (r.error) { err.value = r.error.message; return }
  list.value = r.data || []
}
const edit = (c: any) => { co.value = { ...c }; err.value = '' }
async function save() {
  busy.value = true; err.value = ''
  const v = co.value
  const r = await db.rpc('dealer_company_save', { p: { id: v.id, dealer_id: props.dealerId, name: v.name, reg_no: v.reg_no, address: v.address, attn: v.attn, email: v.email, phone: v.phone, active: v.active !== false } })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  co.value = null; await load()
}
async function remove() {
  if (!await askYes(`Remove ${co.value.name}? If an invoice already uses it, hide it instead.`, { title: 'Remove company', ok: 'Remove', cancel: 'Keep', danger: true })) return
  busy.value = true; err.value = ''
  const r = await db.rpc('dealer_company_remove', { p_id: co.value.id })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  co.value = null; await load()
}
watch(() => props.dealerId, load)
onMounted(load)
</script>

<style scoped>
.dc-box { border-top: 1px solid var(--line); padding-top: 12px; }
.dc-h { font-size: 14px; margin: 0; } .dc-h3 { font-size: 13px; margin: 0; }
.dc-note { margin: 2px 0 8px; }
.dc-row { display: flex; gap: 10px; align-items: flex-start; padding: 8px 0; border-top: 1px solid var(--line); }
.dc-grow { flex: 1 1 auto; min-width: 0; }
.dc-off { opacity: .55; margin-left: 6px; }
.dc-form { display: grid; gap: 10px; margin-top: 10px; border: 1px solid var(--line); border-radius: 10px; padding: 12px; }
.dc-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.dc-wide { grid-column: 1 / -1; }
.dc-f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .dc-f input, .dc-f textarea { width: 100%; }
.dc-f textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
.dc-check { display: flex; align-items: center; gap: 8px; } .dc-check input { width: auto; height: auto; }
.dc-btns { display: flex; flex-wrap: wrap; gap: 8px; }
.dc-down { color: var(--bad); }
.dc-add { margin-top: 8px; }
@media (max-width: 640px) { .dc-grid { grid-template-columns: 1fr; } }
</style>
