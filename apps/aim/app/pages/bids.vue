<template>
  <div>
    <h1>Bid &amp; Buy</h1>
    <p class="sub">Bids are auction cars: place them, then record the result. Buys are One price cars (ASNET): submit the buy, then confirm it. The dealer sees the status and your note.</p>
    <div class="vseg" role="group" aria-label="Bids or Buys">
      <button type="button" :class="{ on: view === 'bids' }" @click="setView('bids')">Bids</button>
      <button type="button" :class="{ on: view === 'buys' }" @click="setView('buys')">Buys<span v-if="buyCount" class="vn">{{ buyCount }}</span></button>
      <button type="button" :class="{ on: view === 'stock' }" @click="setView('stock')">Stock requests<span v-if="stockCount" class="vn">{{ stockCount }}</span></button>
    </div>
    <BuysBoard v-if="view === 'buys'" />
    <StockRequests v-if="view === 'stock'" />

    <div v-show="view === 'bids'" class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in tabs" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }} <small>{{ counts[t.key] || 0 }}</small></span>
      <span class="grow" />
      <button v-if="tab === 'todo' && copyable.length" class="btn ghost sm" @click="copySheet">{{ copied ? 'Copied' : 'Copy bid sheet' }}</button>
      <button class="btn ghost sm" @click="load">Refresh</button>
    </div>

    <div v-if="err" v-show="view === 'bids'" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" v-show="view === 'bids'" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!groups.length" v-show="view === 'bids'" class="card muted">Nothing here.</div>

    <div v-show="view === 'bids'" class="grid">
      <div v-for="g in groups" :key="g.lot.id" class="card">
        <div class="row">
          <div style="min-width: 0">
            <b>{{ g.lot.brand }} {{ g.lot.model }}</b>
            <div class="muted small">{{ g.lot.venue }} · lot <b>{{ g.lot.lot_no }}</b> · {{ g.lot.auction_date }} · {{ [g.lot.mfg_year, g.lot.grade ? 'grade ' + g.lot.grade : null, g.lot.mileage_km != null ? g.lot.mileage_km.toLocaleString('en-US') + ' km' : null].filter(Boolean).join(' · ') }} · start ¥{{ (g.lot.start_price_jpy || 0).toLocaleString('en-US') }}</div>
          </div>
          <span class="chip" :class="closed(g.lot) ? 'bad' : soon(g.lot) ? 'warn' : 'ac'">{{ closed(g.lot) ? 'deadline passed' : fmtMytDateTime(g.lot.bid_deadline) + ' · ' + left(g.lot.bid_deadline) }}</span>
        </div>

        <div v-for="b in g.bids" :key="b.id" class="bid">
          <div class="who">
            <b>{{ b.ap?.company_name || b.ap?.contact_name || 'AP holder' }}</b>
            <div class="muted small">{{ [b.ap?.contact_name !== b.ap?.company_name ? b.ap?.contact_name : null, b.ap?.phone || b.ap?.whatsapp].filter(Boolean).join(' · ') }}</div>
            <div v-if="b.ap_note" class="small" style="margin-top: 3px">“{{ b.ap_note }}”</div>
            <label v-if="['pending', 'placed', 'won'].includes(b.status)" class="small see"><input type="checkbox" :checked="b.show_won_price" :disabled="busy === b.id" @change="setSees(b, $event)" /> Dealer sees the winning price</label>
            <div v-if="exposure(b.ap)" class="small muted" style="margin-top: 3px" :class="{ down: exposure(b.ap)!.over }">Open orders ¥{{ exposure(b.ap)!.open.toLocaleString('en-US') }} of ¥{{ b.ap.open_limit_jpy.toLocaleString('en-US') }}</div>
          </div>
          <div class="amt">
            <b>¥{{ Number(b.max_bid_jpy).toLocaleString('en-US') }}</b>
            <div class="muted small">{{ rm(b.max_bid_jpy) }}</div>
          </div>
          <div class="st">
            <span class="chip" :class="STATUS[b.status]?.cls">{{ STATUS[b.status]?.label }}</span>
            <div v-if="b.status === 'won'" class="small" style="margin-top: 3px">¥{{ Number(b.final_price_jpy).toLocaleString('en-US') }} <span class="muted">({{ rm(b.final_price_jpy) }})</span><br /><span class="muted">agent fee ¥{{ Number(b.agent_fee_jpy || 0).toLocaleString('en-US') }}<template v-if="b.rebate_jpy"> after a {{ b.rebate_pct }}% volume rebate (¥{{ Number(b.rebate_jpy).toLocaleString('en-US') }} off)</template></span></div>
            <div v-if="b.team_note" class="small muted" style="margin-top: 3px">Note: {{ b.team_note }}</div>
          </div>
          <div v-if="b.status === 'won'" class="stepsrow">
            <div class="row wrap" style="gap: 6px; justify-content: flex-start">
              <span v-for="u in (updates[b.id] || [])" :key="u.id" class="chip ok" :title="u.note || ''">{{ STAGE[u.stage] }} · {{ fmtMytDateTime(u.created_at).slice(0, 11) }}</span>
              <span v-if="!(updates[b.id] || []).length" class="muted small">No order steps yet.</span>
            </div>
            <div class="row wrap" style="gap: 6px; margin-top: 8px; justify-content: flex-start">
              <select v-model="stageSel[b.id]" style="height: 32px"><option value="">Add a step ...</option><option v-for="(label, k) in STAGE" :key="k" :value="k">{{ label }}</option></select>
              <input v-model="stageNote[b.id]" class="note" placeholder="Note to the dealer (optional)" style="max-width: 280px" />
              <button class="btn sm" :disabled="!stageSel[b.id] || busy === b.id" @click="addStep(b)">Add step</button>
            </div>
          </div>
          <div class="act">
            <template v-if="wonFor === b.id">
              <NumInput v-model="wonPrice" placeholder="Winning price ¥" style="width: 150px" />
              <span class="muted small">{{ wonPrice ? rm(wonPrice) : '' }}</span>
              <span v-if="overOffer(b, wonPrice)" class="small down">Above the dealer's ¥{{ theirs(b).toLocaleString('en-US') }}. They do not see the price and will still pay their amount.</span>
              <button class="btn sm" :disabled="!wonPrice || busy === b.id" @click="set(b, 'won', wonPrice)">Save win</button>
              <button class="btn ghost sm" @click="wonFor = null">Cancel</button>
            </template>
            <template v-else>
              <input v-model="notes[b.id]" class="note" placeholder="Note to the dealer (optional)" />
              <div class="row wrap" style="gap: 6px">
                <button v-if="['pending', 'placed', 'won', 'lost'].includes(b.status)" class="btn ghost sm" :disabled="busy === b.id" @click="openFile(b)">Car file</button>
                <button v-if="b.status === 'pending'" class="btn sm" :disabled="busy === b.id" @click="set(b, 'placed')">Mark placed</button>
                <button v-if="['pending', 'placed', 'lost', 'won'].includes(b.status)" class="btn ghost sm" @click="wonFor = b.id; wonPrice = b.final_price_jpy ? Number(b.final_price_jpy) : null">Won ...</button>
                <button v-if="['pending', 'placed'].includes(b.status)" class="btn ghost sm" :disabled="busy === b.id" @click="set(b, 'lost')">Not won</button>
                <button v-if="b.status === 'pending'" class="btn ghost sm down" :disabled="busy === b.id" @click="set(b, 'rejected')">Reject</button>
                <button v-if="['placed', 'lost', 'won', 'rejected'].includes(b.status)" class="btn ghost sm" :disabled="busy === b.id" @click="set(b, 'pending')">Back to waiting</button>
              </div>
            </template>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime, timeLeft, ORDER_STAGE_LABELS } from '@aim/core'

const db = useDb()
const now = useNow()
const { loadRate, rm } = useRate()
const bidCount = useState<number | null>('bid-count', () => null)
const buyCount = useState<number | null>('buy-count', () => null)
const route = useRoute()
const view = ref<'bids' | 'buys' | 'stock'>(route.query.view === 'buys' ? 'buys' : route.query.view === 'stock' ? 'stock' : 'bids')
const stockCount = useState<number | null>('stock-req-count', () => null)
function setView(v: 'bids' | 'buys' | 'stock') { view.value = v; navigateTo({ path: route.path, query: v === 'bids' ? {} : { view: v } }, { replace: true }) }
const bids = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('todo')
const STAGE: Record<string, string> = ORDER_STAGE_LABELS
const updates = reactive<Record<string, any[]>>({}), stageSel = reactive<Record<string, string>>({}), stageNote = reactive<Record<string, string>>({})
const wonFor = ref(''), wonPrice = ref<number | null>(null), notes = reactive<Record<string, string>>({}), copied = ref(false)

const STATUS: Record<string, { label: string; cls: string }> = {
  pending: { label: 'To place', cls: 'warn' }, placed: { label: 'Placed', cls: 'ac' }, won: { label: 'Won', cls: 'ok' },
  lost: { label: 'Not won', cls: '' }, cancelled: { label: 'Cancelled by dealer', cls: '' }, rejected: { label: 'Rejected', cls: 'bad' },
}
const TABS: Record<string, string[]> = { todo: ['pending'], placed: ['placed'], won: ['won'], lost: ['lost'], other: ['cancelled', 'rejected'] }
const tabs = [{ key: 'todo', label: 'To place' }, { key: 'placed', label: 'Placed' }, { key: 'won', label: 'Won' }, { key: 'lost', label: 'Not won' }, { key: 'other', label: 'Cancelled / rejected' }]
const counts = computed(() => Object.fromEntries(Object.entries(TABS).map(([k, st]) => [k, bids.value.filter((b) => st.includes(b.status)).length])))

const closed = (l: any) => new Date(l.bid_deadline).getTime() <= now.value
const soon = (l: any) => new Date(l.bid_deadline).getTime() - now.value < 3 * 3600_000
const left = (iso: string) => timeLeft(iso, now.value).label

const groups = computed(() => {
  const m = new Map<string, { lot: any; bids: any[] }>()
  for (const b of bids.value.filter((x) => TABS[tab.value]!.includes(x.status))) {
    if (!b.lots) continue
    ;(m.get(b.lot_id) || m.set(b.lot_id, { lot: b.lots, bids: [] }).get(b.lot_id)!).bids.push(b)
  }
  const out = [...m.values()]
  for (const g of out) g.bids.sort((a, b) => Number(b.max_bid_jpy) - Number(a.max_bid_jpy))
  // to place / placed: soonest deadline first; results: newest first
  const asc = tab.value === 'todo' || tab.value === 'placed'
  return out.sort((a, b) => (asc ? 1 : -1) * String(a.lot.bid_deadline).localeCompare(String(b.lot.bid_deadline)))
})

// what each dealer has open in total, against their own limit
function exposure(ap: any) {
  if (!ap || ap.open_limit_jpy == null) return null
  const open = bids.value.filter((b) => b.ap_id === ap.id && ['pending', 'placed'].includes(b.status)).reduce((s, b) => s + Number(b.max_bid_jpy), 0)
  return { open, over: open > Number(ap.open_limit_jpy) }
}

const copyable = computed(() => groups.value.filter((g) => !closed(g.lot)))
async function copySheet() {
  const lines = copyable.value.flatMap((g) => g.bids.map((b) => `${g.lot.venue} | lot ${g.lot.lot_no} | ${g.lot.brand} ${g.lot.model} | grade ${g.lot.grade || '-'} | max ¥${Number(b.max_bid_jpy).toLocaleString('en-US')} | ${b.ap?.company_name || b.ap?.contact_name || ''} | closes ${fmtMytDateTime(g.lot.bid_deadline)}`))
  try { await navigator.clipboard.writeText(lines.join('\n')); copied.value = true; setTimeout(() => (copied.value = false), 2000) } catch { err.value = 'Could not copy: your browser blocked the clipboard' }
}

async function load() {
  loading.value = true; err.value = ''
  try {
    await loadRate()
    const { data, error } = await db.from('bids')
      .select('id,ap_id,lot_id,max_bid_jpy,offer_jpy,show_won_price,status,ap_note,team_note,final_price_jpy,agent_fee_jpy,rebate_pct,rebate_jpy,created_at,decided_at,ap:profiles!ap_id(id,company_name,contact_name,phone,whatsapp,open_limit_jpy),lots(id,brand,model,grade,mfg_year,mileage_km,venue,auction_date,lot_no,start_price_jpy,bid_deadline)')
      .order('created_at', { ascending: false }).limit(1000)
    if (error) throw error
    bids.value = data || []
    bidCount.value = bids.value.filter((b) => b.status === 'pending').length + (buyCount.value || 0)
    const wonIds = bids.value.filter((b) => b.status === 'won').map((b) => b.id)
    for (const k of Object.keys(updates)) delete updates[k]
    if (wonIds.length) {
      const u = await db.from('order_updates').select('*').in('bid_id', wonIds).order('created_at')
      if (u.error) throw u.error
      for (const r of u.data || []) (updates[r.bid_id] ||= []).push(r)
    }
  } catch (e: any) { err.value = e.message } finally { loading.value = false }
}

async function addStep(b: any) {
  busy.value = b.id; err.value = ''
  try {
    const { error } = await db.from('order_updates').insert({ bid_id: b.id, stage: stageSel[b.id], note: (stageNote[b.id] || '').trim() || null })
    if (error) throw error
    stageSel[b.id] = ''; stageNote[b.id] = ''
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}

// the Japan car file of this order (made the first time it is asked for)
async function openFile(b: any) {
  busy.value = b.id; err.value = ''
  const { data, error } = await db.rpc('car_file_from_bid', { p_bid: b.id })
  busy.value = ''
  if (error) { err.value = error.message; return }
  await navigateTo(`/japan/${data}`)
}

// a dealer who does not see the winning price pays their own amount, whatever the car cost
const theirs = (b: any) => Number(b.offer_jpy ?? b.max_bid_jpy)
const overOffer = (b: any, price?: number | null) => !b.show_won_price && !!price && Number(price) > theirs(b)
async function setSees(b: any, e: Event) {
  const box = e.target as HTMLInputElement
  busy.value = b.id; err.value = ''
  const { error } = await db.from('bids').update({ show_won_price: box.checked }).eq('id', b.id)
  if (error) { err.value = error.message; box.checked = b.show_won_price } else b.show_won_price = box.checked
  busy.value = ''
}

async function set(b: any, status: string, final?: number | null) {
  if (status === 'won' && overOffer(b, final) && !await askYes(`The winning price is above the dealer's ¥${theirs(b).toLocaleString('en-US')}. They will still pay their amount, so check the price.`, { title: 'Price above the offer', ok: 'Save the win', cancel: 'Go back', danger: true })) return
  if (status === 'rejected' && !await askYes('Reject this order? The dealer will see it as rejected.', { title: 'Reject order', ok: 'Reject', danger: true })) return
  busy.value = b.id; err.value = ''
  try {
    const { error } = await db.rpc('staff_set_bid', { p_bid: b.id, p_status: status, p_final: final ?? null, p_note: (notes[b.id] || '').trim() || null })
    if (error) throw error
    wonFor.value = ''; notes[b.id] = ''
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}

onMounted(load)
</script>

<style scoped>
.vseg { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; margin: 4px 0 14px; }
.vseg button { background: var(--s2); border: 0; padding: 7px 16px; cursor: pointer; color: inherit; font: inherit; display: inline-flex; align-items: center; gap: 6px; }
.vseg button + button { border-left: 1px solid var(--line); }
.vseg button.on { background: var(--ac); color: var(--onac, #1a0b05); font-weight: 700; }
.vn { font-size: 10.5px; background: var(--acbg); color: var(--ac2); border-radius: 20px; padding: 1px 7px; font-weight: 700; }
.on .vn { background: #1a0b05; }
.bid { display: grid; grid-template-columns: minmax(0, 1.3fr) 110px minmax(0, 1fr) minmax(0, 1.5fr); gap: 14px; align-items: start; padding: 12px 0 2px; margin-top: 12px; border-top: 1px solid var(--line); }
.stepsrow { grid-column: 1 / -1; background: var(--s2); border-radius: 10px; padding: 10px 12px; }
.amt { text-align: right; } .amt b { font-size: 16px; }
.see { display: flex; align-items: center; gap: 6px; margin-top: 6px; cursor: pointer; color: var(--mu); }
.act { display: grid; gap: 8px; justify-items: start; }
.note { width: 100%; height: 34px; font-size: 13px; }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; }
.down { color: var(--bad); }
@media (max-width: 900px) { .bid { grid-template-columns: 1fr 1fr; } .amt { text-align: left; } .act { grid-column: 1 / -1; } }
</style>
