<template>
  <div>
    <h1>AP leads</h1>
    <p class="sub">AP holders who opened the promo link and pressed <b>Ask</b>, <b>Bid</b> or <b>Buy</b> on a car. They have no login yet: call or WhatsApp them, send the invitation to register, agree the terms of payment and the CIF price per car, and only then bid or buy for them.</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px; justify-content: flex-start">
      <button v-for="t in tabs" :key="t.k" class="btn sm" :class="{ ghost: tab !== t.k }" @click="tab = t.k">{{ t.label }} <span v-if="count(t.k)" class="chip" style="margin-left: 4px">{{ count(t.k) }}</span></button>
      <NuxtLink to="/offer" class="btn ghost sm" style="text-decoration: none; margin-left: auto">Publish the list →</NuxtLink>
    </div>

    <div v-if="loading" class="muted">Loading ...</div>
    <div v-else-if="!shown.length" class="card muted">Nothing here.</div>
    <div v-else class="grid">
      <div v-for="x in shown" :key="x.id" class="card lead">
        <div class="top">
          <span class="chip" :class="x.kind === 'ask' ? '' : 'ok'">{{ KIND[x.kind] }}</span>
          <b>{{ x.car_title || 'a car' }}</b>
          <span class="muted small" style="margin-left: auto">{{ fmtMytDateTime(x.created_at) }} MYT</span>
        </div>
        <div class="who"><b>{{ x.name }}</b><span v-if="x.company" class="muted"> · {{ x.company }}</span></div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start; margin: 6px 0">
          <a :href="`https://wa.me/${x.phone.replace(/[^0-9]/g, '')}`" target="_blank" rel="noopener" class="btn ghost sm" style="text-decoration: none">WhatsApp {{ x.phone }}</a>
          <a :href="`tel:${x.phone}`" class="btn ghost sm" style="text-decoration: none">Call</a>
          <a v-if="x.email" :href="`mailto:${x.email}`" class="btn ghost sm" style="text-decoration: none">{{ x.email }}</a>
          <span v-if="x.ref_code" class="chip" title="The marketing person or introducer whose link this came from">via {{ x.ref_code }}</span>
        </div>
        <div v-if="x.message" class="msg">{{ x.message }}</div>
        <div class="row wrap" style="gap: 8px; margin-top: 10px; justify-content: flex-start">
          <label class="f" style="margin: 0; flex: 1 1 220px">Note<input v-model="note[x.id]" maxlength="1000" placeholder="What was agreed" /></label>
          <select :value="x.status" @change="set(x, ($event.target as HTMLSelectElement).value)">
            <option v-for="s in STATUS" :key="s.k" :value="s.k">{{ s.label }}</option>
          </select>
          <button class="btn ghost sm" :disabled="busy === x.id" @click="set(x, x.status)">Save note</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const rows = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('new')
const note = reactive<Record<string, string>>({})
const KIND: Record<string, string> = { ask: 'Question', bid: 'Wants to bid', buy: 'Wants to buy' }
const STATUS = [{ k: 'new', label: 'New' }, { k: 'contacted', label: 'Contacted' }, { k: 'invited', label: 'Invitation sent' }, { k: 'closed', label: 'Closed' }]
const tabs = [{ k: 'new', label: 'New' }, { k: 'contacted', label: 'Contacted' }, { k: 'invited', label: 'Invited' }, { k: 'closed', label: 'Closed' }, { k: 'all', label: 'All' }]
const count = (k: string) => (k === 'all' ? 0 : rows.value.filter((r) => r.status === k).length)
const shown = computed(() => rows.value.filter((r) => tab.value === 'all' || r.status === tab.value))

async function load() {
  const { data, error } = await db.from('promo_leads').select('*').order('created_at', { ascending: false }).limit(500)
  if (error) throw error
  rows.value = data || []
  for (const r of rows.value) note[r.id] = r.staff_note || ''
}
async function set(x: any, status: string) {
  busy.value = x.id; err.value = ''
  try {
    const { error } = await db.rpc('promo_lead_set', { p_id: x.id, p_status: status, p_note: note[x.id] || '' })
    if (error) throw error
    x.status = status; x.staff_note = note[x.id] || ''
    useState<number | null>('new-leads').value = rows.value.filter((r) => r.status === 'new').length
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = e.message } finally { loading.value = false } })
</script>

<style scoped>
.lead .top { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.msg { background: var(--s2); border-radius: 8px; padding: 8px 10px; white-space: pre-line; font-size: 14px; }
</style>
