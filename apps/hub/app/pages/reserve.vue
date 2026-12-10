<template>
  <div>
    <h1>Reserve</h1>
    <p class="sub">Dealers ask to buy a ready stock car here. The manager reserves the car for the dealer, then sells it at the CIF price: the sale becomes a normal dealer order on the car file. Prices and what dealers see are set in Japan &rsaquo; Stock.</p>
    <div class="vseg" role="group" aria-label="Reserve">
      <button type="button" :class="{ on: view === 'requests' }" @click="view = 'requests'">Requests<span v-if="reqCount" class="vn">{{ reqCount }}</span></button>
      <button v-if="boss" type="button" :class="{ on: view === 'reserved' }" @click="view = 'reserved'">Reserved cars<span v-if="reserved.length" class="vn">{{ reserved.length }}</span></button>
    </div>

    <StockRequests v-show="view === 'requests'" @changed="load" />

    <div v-if="view === 'reserved' && boss">
      <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
      <div class="card" style="margin-bottom: 14px">
        <h2>Reserve a car for a dealer</h2>
        <div class="form">
          <label class="f">Car<select v-model="rc.car"><option :value="null">Choose a stock car</option><option v-for="c in free" :key="c.id" :value="c.id">{{ c.no }} · {{ [c.brand, c.model, c.mfg_year].filter(Boolean).join(' ') }}</option></select></label>
          <label class="f">Dealer<select v-model="rc.dealer"><option :value="null">Choose the dealer</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select></label>
          <div class="row" style="align-items: end; justify-content: flex-start"><button class="btn sm" :disabled="busy === 'new' || !rc.car || !rc.dealer" @click="reserve(rc.car!, rc.dealer!)">Reserve</button></div>
        </div>
      </div>
      <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
      <div v-else-if="!reserved.length" class="card muted">No reserved cars.</div>
      <div class="grid">
        <div v-for="c in reserved" :key="c.id" class="card">
          <div class="row">
            <div style="min-width: 0"><b>{{ [c.brand, c.model, c.mfg_year].filter(Boolean).join(' ') }}</b><div class="muted small">{{ c.no }} · {{ c.chassis_no }}</div></div>
            <span class="chip warn">Reserved: {{ c.reserved_name }}</span>
          </div>
          <div class="kv"><span>Selling price</span><b>{{ c.sell_price_jpy ? yen(c.sell_price_jpy) + ' CIF' : 'not set: set it in Stock' }}</b></div>
          <div v-if="sellFor === c.id" class="form" style="margin-top: 10px">
            <label class="f">Selling price, CIF (¥)<NumInput v-model="sf.price" /></label>
            <label class="f">Deposit asked (¥)<NumInput v-model="sf.deposit" /></label>
            <div class="row wrap" style="gap: 6px; justify-content: flex-start; grid-column: 1 / -1">
              <button class="btn sm" :disabled="busy === c.id || !sf.price" @click="sell(c)">Sell and make the dealer order</button>
              <button class="btn ghost sm" @click="sellFor = ''">Cancel</button>
            </div>
          </div>
          <div v-else class="row wrap" style="gap: 6px; justify-content: flex-start; margin-top: 10px">
            <button class="btn sm" @click="sellFor = c.id; sf.price = c.sell_price_jpy ? Number(c.sell_price_jpy) : null; sf.deposit = null">Sell to {{ c.reserved_name }}</button>
            <button class="btn ghost sm" :disabled="busy === c.id" @click="release(c)">Release</button>
            <NuxtLink :to="'/japan/' + c.id" class="btn ghost sm">Open car file</NuxtLink>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { yen } = useJp()
const { profile } = useAuth()
const boss = computed(() => profile.value?.role === 'admin' || profile.value?.role === 'manager')
const route = useRoute()
const view = ref<'requests' | 'reserved'>(route.query.tab === 'reserved' ? 'reserved' : 'requests')
const rows = ref<any[]>([]), dealers = ref<any[]>([]), loading = ref(false), err = ref(''), busy = ref(''), sellFor = ref('')
const reqCount = useState<number | null>('stock-req-count', () => null)
const rc = reactive<{ car: string | null; dealer: string | null }>({ car: null, dealer: null })
const sf = reactive<{ price: number | null; deposit: number | null }>({ price: null, deposit: null })
const reserved = computed(() => rows.value.filter((c) => c.in_stock && c.reserved_dealer_id))
const free = computed(() => rows.value.filter((c) => c.in_stock && !c.reserved_dealer_id))

async function load() {
  if (!boss.value) return
  loading.value = true; err.value = ''
  try {
    const [r, d] = await Promise.all([db.rpc('stock_list'), db.rpc('jp_dealers')])
    if (r.error) throw r.error
    rows.value = (r.data as any[]) || []; dealers.value = (d.data as any[]) || []
  } catch (e: any) { err.value = e.message } finally { loading.value = false }
}
async function reserve(car: string, dealer: string) {
  busy.value = 'new'; err.value = ''
  const { error } = await db.rpc('stock_reserve', { p_file: car, p_dealer: dealer })
  busy.value = ''
  if (error) { err.value = error.message; return }
  rc.car = null; rc.dealer = null; await load()
}
async function release(c: any) {
  if (!await askYes(`Release ${[c.brand, c.model].filter(Boolean).join(' ')} from ${c.reserved_name}? It goes back to stock.`, { title: 'Release the car', ok: 'Release', cancel: 'Keep it reserved' })) return
  busy.value = c.id; err.value = ''
  const { error } = await db.rpc('stock_reserve', { p_file: c.id, p_dealer: null })
  busy.value = ''
  if (error) err.value = error.message; else await load()
}
async function sell(c: any) {
  if (!await askYes(`Sell ${[c.brand, c.model].filter(Boolean).join(' ')} to ${c.reserved_name} for ${yen(sf.price)} CIF? It becomes a dealer order on the car file ${c.no}.`, { title: 'Sell from stock', ok: 'Sell', cancel: 'Go back' })) return
  busy.value = c.id; err.value = ''
  const { error } = await db.rpc('stock_sell', { p_file: c.id, p_dealer: c.reserved_dealer_id, p_price: sf.price, p_basis: 'cif', p_deposit: sf.deposit })
  busy.value = ''
  if (error) { err.value = error.message; return }
  sellFor.value = ''; await load()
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
.kv { display: flex; justify-content: space-between; gap: 10px; padding: 8px 0 0; font-size: 13.5px; } .kv span { color: var(--mu); }
.form { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 10px; }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; display: inline-flex; align-items: center; }
</style>
