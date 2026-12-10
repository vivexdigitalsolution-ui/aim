<template>
  <div>
    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in TABS" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }} <small>{{ counts[t.key] || 0 }}</small></span>
      <span class="grow" />
      <button class="btn ghost sm" @click="load">Refresh</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list.length" class="card muted">Nothing here.<template v-if="tab === 'to_buy'"> A dealer's “Ask to buy” on a One price car, or “Start a buy” on the car page, shows up here.</template></div>

    <div class="grid">
      <div v-for="b in list" :key="b.id" class="card">
        <div class="row">
          <div style="min-width: 0">
            <b>{{ [b.brand, b.model, b.mfg_year].filter(Boolean).join(' ') }}</b> <span class="chip">One price</span>
            <div class="muted small">{{ [b.venue ? String(b.venue).toUpperCase() : null, b.lot_ref ? 'lot ' + b.lot_ref : null, b.grade ? 'grade ' + b.grade : null, b.mileage_km != null ? Number(b.mileage_km).toLocaleString('en-US') + ' km' : null, b.chassis_no].filter(Boolean).join(' · ') }}</div>
          </div>
          <span class="chip" :class="STATUS[b.status]?.cls">{{ STATUS[b.status]?.label }}</span>
        </div>
        <div class="bid">
          <div>
            <b>{{ b.dealers?.name || 'Dealer' }}</b>
            <div class="muted small">{{ b.started_by === 'dealer' ? 'Asked in AIM · ' : 'Started by staff · ' }}{{ fmtMytDateTime(b.created_at) }}</div>
            <div v-if="b.ap_note" class="small" style="margin-top: 3px">“{{ b.ap_note }}”</div>
            <div v-if="b.team_note" class="small muted" style="margin-top: 3px">Note: {{ b.team_note }}</div>
          </div>
          <div class="amt"><b>¥{{ Number(b.price_jpy || 0).toLocaleString('en-US') }}</b><div class="muted small">{{ rm(b.price_jpy) }}</div></div>
          <div v-if="b.submitted_at || b.pay_by" class="small">
            <div v-if="b.submitted_at"><span class="muted">Purchase date</span> {{ fmtMytDateTime(b.submitted_at) }}</div>
            <div v-if="b.pay_by"><span class="muted">Pay ASNET by</span> {{ b.pay_by }}</div>
          </div>
        </div>

        <div v-if="open === b.id" class="form">
          <label class="f">Purchase date and time (Malaysia time)<input v-model="f.when" type="datetime-local" /></label>
          <label class="f">Pay ASNET by<input v-model="f.pay" type="date" /></label>
          <label class="f">Price (¥)<NumInput v-model="f.price" /></label>
          <label class="f" style="grid-column: 1 / -1">Note (optional)<input v-model="f.note" /></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; grid-column: 1 / -1">
            <button class="btn sm" :disabled="busy === b.id || !f.pay || !f.price" @click="submit(b, f.target)">{{ f.target === 'confirmed' ? 'Save as confirmed' : 'Save as submitted' }}</button>
            <button class="btn ghost sm" @click="open = ''">Cancel</button>
          </div>
        </div>
        <div v-else class="row wrap" style="gap: 6px; justify-content: flex-start; margin-top: 10px">
          <button v-if="b.status === 'to_buy'" class="btn sm" @click="openForm(b, 'submitted')">Submit buy to ASNET</button>
          <button v-if="b.status === 'submitted'" class="btn sm" :disabled="busy === b.id" @click="openForm(b, 'confirmed')">Confirmed</button>
          <NuxtLink v-if="b.file_id" :to="'/japan/' + b.file_id" class="btn sm">Open car file</NuxtLink>
          <button v-if="b.status === 'to_buy' || b.status === 'submitted'" class="btn ghost sm down" :disabled="busy === b.id" @click="reject(b)">Reject (sold already)</button>
          <button v-if="!b.file_id && ['submitted', 'rejected', 'cancelled'].includes(b.status)" class="btn ghost sm" :disabled="busy === b.id" @click="back(b)">Back to waiting</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const { loadRate, rm } = useRate()
const buyCount = useState<number | null>('buy-count', () => null)
const rows = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('to_buy'), open = ref('')
const f = reactive<{ when: string; pay: string; price: number | null; note: string; target: string }>({ when: '', pay: '', price: null, note: '', target: 'submitted' })
const STATUS: Record<string, { label: string; cls: string }> = {
  to_buy: { label: 'To buy', cls: 'warn' }, submitted: { label: 'Submitted', cls: 'ac' }, confirmed: { label: 'Confirmed', cls: 'ok' },
  rejected: { label: 'Rejected', cls: 'bad' }, cancelled: { label: 'Cancelled', cls: '' },
}
const GROUP: Record<string, string[]> = { to_buy: ['to_buy'], submitted: ['submitted'], confirmed: ['confirmed'], other: ['rejected', 'cancelled'] }
const TABS = [{ key: 'to_buy', label: 'To buy' }, { key: 'submitted', label: 'Submitted' }, { key: 'confirmed', label: 'Confirmed' }, { key: 'other', label: 'Rejected / cancelled' }]
const counts = computed(() => Object.fromEntries(Object.entries(GROUP).map(([k, st]) => [k, rows.value.filter((b) => st.includes(b.status)).length])))
const list = computed(() => rows.value.filter((b) => GROUP[tab.value]!.includes(b.status)))

// the form takes and gives Malaysia time (UTC+8)
const toLocal = (iso: string | null) => new Date((iso ? new Date(iso).getTime() : Date.now()) + 8 * 3600_000).toISOString().slice(0, 16)
const fromLocal = (s: string) => (s ? new Date(s + ':00+08:00').toISOString() : null)

async function load() {
  loading.value = true; err.value = ''
  try {
    await loadRate().catch(() => {})
    const { data, error } = await db.from('one_price_buys').select('*,dealers(name,phone,whatsapp)').order('created_at', { ascending: false }).limit(500)
    if (error) throw error
    rows.value = data || []
    buyCount.value = rows.value.filter((b) => b.status === 'to_buy').length
  } catch (e: any) { err.value = String(e.message || e).includes('one_price_buys') ? 'Buys are not set up yet: run database file 117.' : e.message } finally { loading.value = false }
}
function openForm(b: any, target: string) {
  open.value = b.id; f.target = target; f.when = toLocal(b.submitted_at); f.pay = b.pay_by || ''; f.price = b.price_jpy ? Number(b.price_jpy) : null; f.note = ''
}
async function setStatus(b: any, status: string, extra: Record<string, unknown> = {}) {
  busy.value = b.id; err.value = ''
  try {
    const { error } = await db.rpc('buy_set', { p_id: b.id, p_status: status, p_pay_by: null, p_submitted_at: null, p_note: null, p_price: null, ...extra })
    if (error) throw error
    open.value = ''
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
const submit = (b: any, status: string) => setStatus(b, status, { p_pay_by: f.pay || null, p_submitted_at: fromLocal(f.when), p_price: f.price, p_note: f.note.trim() || null })
async function reject(b: any) {
  if (!await askYes('Reject this buy? Use it when the car is already sold. The dealer will see it as rejected.', { title: 'Reject buy', ok: 'Reject', danger: true })) return
  await setStatus(b, 'rejected')
}
const back = (b: any) => setStatus(b, 'to_buy')
onMounted(load)
</script>

<style scoped>
.bid { display: grid; grid-template-columns: minmax(0, 1.4fr) 120px minmax(0, 1fr); gap: 14px; align-items: start; padding: 12px 0 2px; margin-top: 12px; border-top: 1px solid var(--line); }
.amt { text-align: right; } .amt b { font-size: 16px; }
.form { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 10px; background: var(--s2); border-radius: 10px; padding: 12px; margin-top: 10px; }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; display: inline-flex; align-items: center; }
.down { color: var(--bad); }
@media (max-width: 900px) { .bid { grid-template-columns: 1fr 1fr; } .amt { text-align: left; } }
</style>
