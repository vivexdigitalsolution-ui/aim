<template>
  <div>
    <h1>Stock</h1>
    <p class="sub">PAW-J cars we already own. Set the selling price (CIF for Malaysia, FOB for other countries), reserve a car for a dealer, or sell it. A sale becomes a normal dealer order on the same car file. Admin and manager only.</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in TABS" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }} <small>{{ counts[t.key] || 0 }}</small></span>
      <span class="grow" />
      <input v-model="q" class="search" placeholder="Search car, chassis, number" />
      <button class="btn ghost sm" @click="load">Refresh</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list.length && !err" class="card muted">No cars here.</div>

    <div class="grid">
      <div v-for="c in list" :key="c.id" class="card">
        <div class="row">
          <div style="min-width: 0">
            <b>{{ [c.brand, c.model, c.mfg_year].filter(Boolean).join(' ') }}</b>
            <div class="muted small">{{ c.no }} · {{ [c.auction_house, c.lot_no ? 'lot ' + c.lot_no : null, c.grade ? 'grade ' + c.grade : null, c.mileage_km != null ? Number(c.mileage_km).toLocaleString('en-US') + ' km' : null, c.chassis_no].filter(Boolean).join(' · ') }}</div>
          </div>
          <span class="chip" :class="state(c).cls">{{ state(c).label }}</span>
        </div>
        <div class="kv"><span>Bought</span><b>{{ c.won_at ? fmtMytDateTime(c.won_at).slice(0, 11) : '—' }} · cost {{ yen(c.cost_jpy) }}</b></div>

        <div v-if="c.in_stock" class="price">
          <label class="f">Selling price (¥)<NumInput v-model="ed[c.id].price" /></label>
          <label class="f">Basis<select v-model="ed[c.id].basis"><option value="cif">CIF (Malaysia)</option><option value="fob">FOB (other countries)</option></select></label>
          <button class="btn ghost sm" :disabled="busy === c.id || !changed(c)" @click="savePrice(c)">Save price</button>
        </div>
        <div v-else class="kv"><span>Sold for</span><b>{{ yen(c.sell_price_jpy) }} {{ (c.sell_basis || 'cif').toUpperCase() }} · {{ c.sold_to }}</b></div>

        <div v-if="sellFor === c.id" class="form">
          <label class="f">Dealer<select v-model="sf.dealer"><option :value="null">Choose the dealer</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select></label>
          <label class="f">Selling price (¥)<NumInput v-model="sf.price" /></label>
          <label class="f">Basis<select v-model="sf.basis"><option value="cif">CIF (Malaysia)</option><option value="fob">FOB (other countries)</option></select></label>
          <label class="f">Deposit asked (¥)<NumInput v-model="sf.deposit" /></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; grid-column: 1 / -1">
            <button class="btn sm" :disabled="busy === c.id || !sf.dealer || !sf.price" @click="sell(c)">Sell and make the dealer order</button>
            <button class="btn ghost sm" @click="sellFor = ''">Cancel</button>
          </div>
        </div>
        <div v-else-if="resFor === c.id" class="form">
          <label class="f">Reserve for<select v-model="rf"><option :value="null">Choose the dealer</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; align-items: end">
            <button class="btn sm" :disabled="busy === c.id || !rf" @click="reserve(c, rf)">Reserve</button>
            <button class="btn ghost sm" @click="resFor = ''">Cancel</button>
          </div>
        </div>
        <div v-else class="row wrap" style="gap: 6px; justify-content: flex-start; margin-top: 10px">
          <button v-if="c.in_stock" class="btn sm" @click="openSell(c)">Sell to a dealer</button>
          <button v-if="c.in_stock && !c.reserved_dealer_id" class="btn ghost sm" @click="resFor = c.id; rf = null">Reserve</button>
          <button v-if="c.in_stock && c.reserved_dealer_id" class="btn ghost sm" :disabled="busy === c.id" @click="reserve(c, null)">Release</button>
          <NuxtLink :to="'/japan/' + c.id" class="btn ghost sm">Open car file</NuxtLink>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const { yen } = useJp()
const rows = ref<any[]>([]), dealers = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('in'), q = ref('')
const ed = reactive<Record<string, { price: number | null; basis: string }>>({})
const sellFor = ref(''), resFor = ref(''), rf = ref<string | null>(null)
const sf = reactive<{ dealer: string | null; price: number | null; basis: string; deposit: number | null }>({ dealer: null, price: null, basis: 'cif', deposit: null })

const state = (c: any) => (!c.in_stock ? { label: 'Sold', cls: '' } : c.reserved_dealer_id ? { label: 'Reserved: ' + c.reserved_name, cls: 'warn' } : { label: 'In stock', cls: 'ok' })
const GROUP: Record<string, (c: any) => boolean> = { in: (c) => c.in_stock && !c.reserved_dealer_id, res: (c) => c.in_stock && !!c.reserved_dealer_id, sold: (c) => !c.in_stock, all: () => true }
const TABS = [{ key: 'in', label: 'In stock' }, { key: 'res', label: 'Reserved' }, { key: 'sold', label: 'Sold' }, { key: 'all', label: 'All' }]
const counts = computed(() => Object.fromEntries(Object.entries(GROUP).map(([k, fn]) => [k, rows.value.filter(fn).length])))
const list = computed(() => {
  const s = q.value.trim().toLowerCase()
  return rows.value.filter(GROUP[tab.value]!).filter((c) => !s || [c.brand, c.model, c.chassis_no, c.no, c.lot_no].filter(Boolean).join(' ').toLowerCase().includes(s))
})
const changed = (c: any) => Number(ed[c.id]?.price || 0) !== Number(c.sell_price_jpy || 0) || ed[c.id]?.basis !== (c.sell_basis || 'cif')

async function load() {
  loading.value = true; err.value = ''
  try {
    const [r, d] = await Promise.all([db.rpc('stock_list'), db.rpc('jp_dealers')])
    if (r.error) throw r.error
    rows.value = (r.data as any[]) || []
    dealers.value = (d.data as any[]) || []
    for (const c of rows.value) ed[c.id] = { price: c.sell_price_jpy ? Number(c.sell_price_jpy) : null, basis: c.sell_basis || 'cif' }
  } catch (e: any) { err.value = /stock_list|schema cache/.test(String(e.message)) ? 'The Stock page is not set up yet: run database files 116 and 117.' : e.message } finally { loading.value = false }
}
async function run(c: any, fn: () => PromiseLike<{ error: any }>) {
  busy.value = c.id; err.value = ''
  try { const { error } = await fn(); if (error) throw error; await load() } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
const savePrice = (c: any) => run(c, () => db.rpc('stock_set_price', { p_file: c.id, p_price: ed[c.id]!.price, p_basis: ed[c.id]!.basis }))
const reserve = (c: any, dealer: string | null) => run(c, () => db.rpc('stock_reserve', { p_file: c.id, p_dealer: dealer })).then(() => { resFor.value = '' })
function openSell(c: any) { sellFor.value = c.id; Object.assign(sf, { dealer: c.reserved_dealer_id || null, price: ed[c.id]?.price || null, basis: ed[c.id]?.basis || 'cif', deposit: null }) }
async function sell(c: any) {
  if (!await askYes(`Sell ${[c.brand, c.model].filter(Boolean).join(' ')} for ${yen(sf.price)} ${sf.basis.toUpperCase()}? It becomes a dealer order on the car file ${c.no}.`, { title: 'Sell from stock', ok: 'Sell', cancel: 'Go back' })) return
  await run(c, () => db.rpc('stock_sell', { p_file: c.id, p_dealer: sf.dealer, p_price: sf.price, p_basis: sf.basis, p_deposit: sf.deposit }))
  sellFor.value = ''
}
onMounted(load)
</script>

<style scoped>
.search { height: 34px; max-width: 240px; font-size: 13px; }
.kv { display: flex; justify-content: space-between; gap: 10px; padding: 8px 0 0; font-size: 13.5px; } .kv span { color: var(--mu); }
.price { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) auto; gap: 10px; align-items: end; margin-top: 10px; }
.form { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 10px; background: var(--s2); border-radius: 10px; padding: 12px; margin-top: 10px; }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; display: inline-flex; align-items: center; }
@media (max-width: 600px) { .price { grid-template-columns: 1fr 1fr; } .price .btn { grid-column: 1 / -1; } .search { max-width: none; flex: 1 1 100%; } }
</style>
