<template>
  <div>
    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in TABS" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }} <small>{{ counts[t.key] || 0 }}</small></span>
      <span class="grow" />
      <button class="btn ghost sm" @click="load">Refresh</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list.length && !err" class="card muted">Nothing here. When a dealer presses “Submit buy” on a Ready stock car, it shows up here.</div>

    <div class="grid">
      <div v-for="r in list" :key="r.id" class="card">
        <div class="row">
          <div style="min-width: 0">
            <b>{{ [r.car_files?.brand, r.car_files?.model, r.car_files?.mfg_year].filter(Boolean).join(' ') }}</b> <span class="chip">Ready stock</span>
            <div class="muted small">{{ r.car_files?.no }}<template v-if="r.car_files?.sell_price_jpy"> · ¥{{ Number(r.car_files.sell_price_jpy).toLocaleString('en-US') }} {{ String(r.car_files.sell_basis || 'cif').toUpperCase() }}</template></div>
          </div>
          <span class="chip" :class="STATUS[r.status]?.cls">{{ STATUS[r.status]?.label }}</span>
        </div>
        <div class="who">
          <b>{{ r.dealers?.name || 'Dealer' }}</b>
          <div class="muted small">{{ [r.dealers?.phone || r.dealers?.whatsapp, fmtMytDateTime(r.created_at)].filter(Boolean).join(' · ') }}</div>
          <div v-if="r.ap_note" class="small" style="margin-top: 3px">“{{ r.ap_note }}”</div>
        </div>
        <div class="row wrap" style="gap: 6px; justify-content: flex-start; margin-top: 10px">
          <button v-if="r.status === 'open' && boss" class="btn sm" :disabled="busy === r.id" @click="act(r, 'reserve')">Reserve for this dealer</button>
          <span v-else-if="r.status === 'open'" class="muted small">The manager reserves the car.</span>
          <NuxtLink v-if="boss && r.status === 'reserved'" to="/reserve?tab=reserved" class="btn sm">Sell it: Reserved cars</NuxtLink>
          <button v-if="r.status === 'open'" class="btn ghost sm" :disabled="busy === r.id" @click="act(r, 'close')">Close</button>
          <button v-if="r.status === 'closed'" class="btn ghost sm" :disabled="busy === r.id" @click="act(r, 'open')">Open again</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const emit = defineEmits<{ changed: [] }>()
const { profile } = useAuth()
const stockCount = useState<number | null>('stock-req-count', () => null)
const boss = computed(() => profile.value?.role === 'admin' || profile.value?.role === 'manager')
const rows = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('open')
const STATUS: Record<string, { label: string; cls: string }> = { open: { label: 'To handle', cls: 'warn' }, reserved: { label: 'Reserved', cls: 'ok' }, closed: { label: 'Closed', cls: '' } }
const TABS = [{ key: 'open', label: 'To handle' }, { key: 'reserved', label: 'Reserved' }, { key: 'closed', label: 'Closed' }]
const counts = computed(() => Object.fromEntries(TABS.map((t) => [t.key, rows.value.filter((r) => r.status === t.key).length])))
const list = computed(() => rows.value.filter((r) => r.status === tab.value))
async function load() {
  loading.value = true; err.value = ''
  try {
    const { data, error } = await db.from('stock_requests').select('*,dealers(name,phone,whatsapp),car_files(no,brand,model,mfg_year,sell_price_jpy,sell_basis)').order('created_at', { ascending: false }).limit(500)
    if (error) throw error
    rows.value = data || []
    stockCount.value = rows.value.filter((r) => r.status === 'open').length
  } catch (e: any) { err.value = String(e.message || e).includes('stock_requests') ? 'Stock requests are not set up yet: run database file 118.' : e.message } finally { loading.value = false }
}
async function act(r: any, action: string) {
  busy.value = r.id; err.value = ''
  try { const { error } = await db.rpc('stock_request_set', { p_id: r.id, p_action: action, p_note: null }); if (error) throw error; await load(); emit('changed') } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
onMounted(load)
</script>

<style scoped>
.who { padding: 12px 0 0; margin-top: 12px; border-top: 1px solid var(--line); }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; display: inline-flex; align-items: center; }
</style>
