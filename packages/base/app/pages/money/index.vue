<template>
  <div class="om">
    <div class="omhead">
      <div><h1>Orders &amp; money</h1><p class="sub">Dealer orders in yen, customer orders in ringgit. Only money an admin has confirmed counts.</p></div>
      <div class="omrow"><NuxtLink v-if="isAdmin" to="/commission" class="btn ghost omb">Commission</NuxtLink><NuxtLink to="/company" class="btn ghost omb">Company profile</NuxtLink><button type="button" class="btn ghost omb" @click="stockCar = stockCar === null ? '' : null">+ Company stock car</button><button type="button" class="btn omb" @click="openNew">+ New customer order</button></div>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="data">
      <form v-if="stockCar !== null" class="card" aria-label="New company stock car" @submit.prevent="createStock">
        <h2>New company stock car</h2>
        <p class="muted small">A car Public Auto World buys as its own stock. Sell it to an end user later, on the same order.</p>
        <label class="f">Car<input v-model="stockCar" required placeholder="e.g. Toyota Alphard 2022 (USS Tokyo lot 12)" /></label>
        <div v-if="stockErr" class="err" style="margin-top: 8px">{{ stockErr }}</div>
        <div class="omrow" style="margin-top: 10px"><button class="btn omb" :disabled="busy || !stockCar.trim()">Make the stock order</button><button type="button" class="btn ghost omb" @click="stockCar = null">Close</button></div>
      </form>

      <form v-if="making" class="card omform" @submit.prevent="create">
        <h2>New customer order</h2>
        <div class="omgrid">
          <label class="f">Customer name<input v-model="nf.party_name" required /></label>
          <label class="f">Phone (WhatsApp)<input v-model="nf.party_phone" inputmode="tel" /></label>
          <label class="f">Car, or what they want<input v-model="nf.car" required /></label>
          <label class="f">Payment<select v-model="nf.pay_type"><option value="cash">Cash</option><option value="loan">Bank loan</option></select></label>
          <label class="f">Car body price<OmNum v-model="nf.body_price" pre="RM" min="0" step="0.01" /></label>
          <label class="f">On-the-road price<OmNum v-model="nf.total_price" pre="RM" min="0" step="0.01" required /></label>
          <label class="f">Deposit by<select v-model="nf.dep_mode"><option value="amount">Amount (RM)</option><option value="percent">% of body price</option></select></label>
          <label class="f">Deposit<OmNum v-model="nf.dep_value" :pre="nf.dep_mode === 'amount' ? 'RM' : undefined" :suf="nf.dep_mode === 'percent' ? '%' : undefined" min="0" step="0.01" required /></label>
          <label v-if="nf.pay_type === 'loan'" class="f">Booking<OmNum v-model="nf.booking_amount" pre="RM" min="0" step="0.01" /></label>
          <label class="f">Ask for the first payment by (optional)<input v-model="nf.deposit_due" type="date" /></label>
        </div>
        <div v-if="nfErr" class="err">{{ nfErr }}</div>
        <div class="omrow"><button class="btn omb" :disabled="busy">Make the order</button><button type="button" class="btn ghost omb" @click="making = false">Close</button></div>
      </form>

      <div class="omtiles">
        <button v-for="t in tiles" :key="t.key" type="button" class="omtile" :class="{ on: show === t.key }" :data-tone="t.tone" :aria-pressed="show === t.key" @click="show = show === t.key ? 'open' : t.key"><b>{{ t.n }}</b><span>{{ t.label }}</span></button>
      </div>
      <div class="muted small" style="margin-bottom: 10px">Outstanding on open orders: <b>{{ omFmt('JPY', sum('JPY')) }}</b> from dealers, <b>{{ omFmt('MYR', sum('MYR')) }}</b> from customers.</div>

      <div v-if="data.won_bids.length" class="card omwon">
        <h2>Won bids without an order ({{ data.won_bids.length }})</h2>
        <div v-for="b in data.won_bids" :key="b.id" class="omline">
          <span><b>{{ b.dealer }}</b> · {{ b.car }} · won at {{ omFmt('JPY', b.price) }}</span>
          <button type="button" class="btn omb" :disabled="busy" @click="fromBid(b.id)">Make dealer order</button>
        </div>
      </div>

      <div class="omrow" style="margin-bottom: 12px">
        <input v-model="search" aria-label="Search orders" placeholder="Search order, name, car" class="omsearch" />
        <button v-for="f in views" :key="f.key" type="button" class="chip tag" :class="{ on: show === f.key }" @click="show = f.key">{{ f.label }}</button>
      </div>
      <div class="card omlist">
        <p v-if="!shown.length" class="muted" style="margin: 0">No order here.</p>
        <div v-for="o in shown" :key="o.id" class="omo">
          <NuxtLink :to="`/money/${o.id}`" class="omc1"><b class="ac">{{ o.no }}</b> <b>{{ o.party }}</b><span class="muted small">{{ o.car }}</span>
            <span v-if="o.kind === 'dealer' && data.ratings[o.ap_id]" class="chip" :class="omRating[data.ratings[o.ap_id].rating]?.cls">Payer: {{ omRating[data.ratings[o.ap_id].rating]?.label }}</span></NuxtLink>
          <div class="omc2"><span>{{ o.stage }}</span><span class="muted small">{{ o.kind === 'dealer' ? 'Dealer' : o.kind === 'stock' ? 'Company stock' : 'Customer · ' + o.pay_type }}</span></div>
          <div class="omc3"><template v-if="o.next_what"><span>{{ omWhat[o.next_what] }} <b>{{ omFmt(o.currency, o.next_amount) }}</b></span><span class="small" :class="o.late_days ? 'omlate' : 'muted'">{{ o.late_days ? o.late_days + ' days late' : o.next_due ? 'due ' + omDay(o.next_due) : 'no due date' }}</span></template><span v-else class="muted">—</span></div>
          <div class="omc4"><span class="chip" :class="o.action.cls">{{ o.action.text }}</span>
            <a v-if="(o.late_days || o.near) && remind(o)" :href="remind(o)" target="_blank" rel="noopener" class="btn ghost sm omb">Remind on WhatsApp</a></div>
        </div>
      </div>

      <details class="card omdet">
        <summary>Dealers: deposit % and payment rating</summary>
        <p class="muted small">The deposit % applies to every order of that dealer invoiced from now on (20 to 50). Rating, last 12 months: Good = nothing late; Watch = 1 or 2 late; Poor = 3 or more, or late now by over 7 days.</p>
        <input v-model="dsearch" aria-label="Search dealers" placeholder="Search dealer" class="omsearch" />
        <div v-for="d in dealersShown" :key="d.id" class="omline">
          <span><b>{{ d.name }}</b> <span class="muted small">{{ d.email }}</span><template v-if="data.ratings[d.id]"> <span class="chip" :class="omRating[data.ratings[d.id].rating]?.cls">{{ omRating[data.ratings[d.id].rating]?.label }}</span> <span class="muted small">{{ data.ratings[d.id].lates }} late · longest {{ data.ratings[d.id].longest }} days</span></template><span v-else class="muted small"> no orders yet</span></span>
          <span class="omrow"><OmNum v-model="pct[d.id]" :aria-label="'Deposit % for ' + d.name" suf="%" min="20" max="50" placeholder="not set" /><button type="button" class="btn ghost sm omb" :disabled="busy || !pct[d.id]" @click="savePct(d.id)">Save %</button></span>
          <span v-if="pctMsg[d.id]" class="small" role="status">{{ pctMsg[d.id] }}</span>
        </div>
      </details>

      <details v-if="isAdmin" class="card omdet">
        <summary>Money settings (admin)</summary>
        <form class="omgrid" @submit.prevent="saveSettings">
          <label class="f">Customer deposit by default<select v-model="sf.cust_dep_mode" @change="sf.cust_dep_value = data.settings.cust_dep_mode === sf.cust_dep_mode ? data.settings.cust_dep_value : ''"><option value="amount">Amount (RM)</option><option value="percent">% of body price</option></select></label>
          <label class="f">Deposit<OmNum v-model="sf.cust_dep_value" :pre="sf.cust_dep_mode === 'amount' ? 'RM' : undefined" :suf="sf.cust_dep_mode === 'percent' ? '%' : undefined" min="0" step="0.01" /></label>
          <label class="f">Usual booking for a loan<OmNum v-model="sf.booking_default" pre="RM" min="0" step="0.01" /></label>
          <label class="f">Dealer deposit due, days after invoice<input v-model="sf.dealer_dep_days" type="number" min="0" max="90" /></label>
          <label class="f">Dealer balance due, days before ETA<input v-model="sf.balance_before_eta" type="number" min="0" max="90" /></label>
          <label class="f">"Due soon" means within, days<input v-model="sf.near_days" type="number" min="1" max="30" /></label>
          <label class="f">Free dealer pays on top of the CIF table<OmNum v-model="sf.normal_extra_jpy" pre="¥" min="0" /></label>
          <p class="omwide small">Company name, logo, signature, Japan bank account, invoice number, ports and terms: <NuxtLink to="/company" class="ac">Company profile</NuxtLink>.</p>
          <label class="f omwide">Ringgit account (printed on customer receipts)<textarea v-model="sf.my_account" rows="3" /></label>
          <div class="omwide omrow"><button class="btn omb" :disabled="busy">Save settings</button><span v-if="sMsg" role="status" class="small">{{ sMsg }}</span></div>
        </form>
      </details>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const route = useRoute()
const { profile } = useAuth()
const isAdmin = computed(() => profile.value?.role === 'admin')
const data = ref<any>(null), loading = ref(true), err = ref(''), busy = ref(false)
const search = ref(''), dsearch = ref(''), show = ref(String(route.query.show || 'open'))
const dealers = ref<{ id: string; name: string; email: string }[]>([]), pct = reactive<Record<string, any>>({}), pctMsg = reactive<Record<string, string>>({})
const sf = reactive<Record<string, any>>({}), sMsg = ref('')
const making = ref(false), nfErr = ref(''), stockCar = ref<string | null>(null), stockErr = ref('')
async function createStock() {
  busy.value = true; stockErr.value = ''
  const { data: id, error } = await db.rpc('money_order_new_stock', { p: { car: stockCar.value } })
  busy.value = false
  if (error) { stockErr.value = commMissing(error) ? 'Run supabase/migrations/83_commission.sql first.' : error.message; return }
  await navigateTo(`/money/${id}`)
}
const nf = reactive<Record<string, any>>({})
const all = computed(() => (data.value?.orders || []).map((o: any) => ({ ...o, action: omAction(o) })))
const FITS: Record<string, (o: any) => boolean> = {
  open: (o) => o.status === 'open' || o.refund_due > 0, late: (o) => o.late_days > 0, near: (o) => o.status === 'open' && o.near && !o.late_days,
  confirm: (o) => o.waiting_n > 0, refund: (o) => o.refund_due > 0, invoice: (o) => o.stage === 'Invoice to issue',
  dealer: (o) => o.kind === 'dealer' && o.status === 'open', customer: (o) => o.kind === 'customer' && o.status === 'open', stock: (o) => o.kind === 'stock' && o.status === 'open', closed: (o) => o.status !== 'open',
}
const count = (k: string) => all.value.filter(FITS[k]!).length
const tiles = computed(() => [
  { key: 'late', label: 'Late', tone: 'bad', n: count('late') }, { key: 'near', label: 'Due soon', tone: 'warn', n: count('near') },
  { key: 'confirm', label: 'Money to check', tone: 'warn', n: count('confirm') }, { key: 'refund', label: 'Refunds due', tone: 'bad', n: count('refund') },
  { key: 'invoice', label: 'Invoices to issue', tone: '', n: count('invoice') },
])
const views = [{ key: 'open', label: 'All open' }, { key: 'dealer', label: 'Dealers' }, { key: 'customer', label: 'Customers' }, { key: 'stock', label: 'Company stock' }, { key: 'closed', label: 'Closed' }]
const shown = computed(() => {
  const s = search.value.trim().toLowerCase()
  return all.value.filter(FITS[show.value] || FITS.open!).filter((o: any) => !s || `${o.no} ${o.invoice_no || ''} ${o.party} ${o.car}`.toLowerCase().includes(s))
    .sort((a: any, b: any) => a.action.rank - b.action.rank || b.late_days - a.late_days || String(a.next_due || '9').localeCompare(String(b.next_due || '9')))
})
const sum = (cur: string) => all.value.filter((o: any) => o.status === 'open' && o.currency === cur).reduce((t: number, o: any) => t + Number(o.outstanding), 0)
const dealersShown = computed(() => dealers.value.filter((d) => (d.name + ' ' + d.email).toLowerCase().includes(dsearch.value.trim().toLowerCase())))
const remind = (o: any) => omRemindLink(o)

async function load() {
  const { data: d, error } = await db.rpc('money_list')
  if (error) throw error
  data.value = d
  Object.assign(sf, (d as any).settings)
}
async function loadDealers() {
  const [p, m] = await Promise.all([
    db.from('profiles').select('id,company_name,contact_name,email').eq('role', 'ap_holder').eq('status', 'active').order('company_name').limit(1000),
    db.from('dealer_money').select('ap_id,deposit_pct').limit(1000),
  ])
  dealers.value = (p.data || []).map((x: any) => ({ id: x.id, name: x.company_name || x.contact_name || x.email, email: x.email || '' }))
  for (const r of (m.data || []) as any[]) pct[r.ap_id] = Number(r.deposit_pct)
}
function openNew() {
  const s = data.value?.settings; if (!s) return
  Object.assign(nf, { party_name: '', party_phone: '', car: '', pay_type: 'cash', body_price: '', total_price: '', dep_mode: s.cust_dep_mode, dep_value: s.cust_dep_value, booking_amount: s.booking_default, deposit_due: '' })
  nfErr.value = ''; making.value = true
}
watch(() => nf.dep_mode, (m, was) => { if (was && making.value) nf.dep_value = data.value.settings.cust_dep_mode === m ? data.value.settings.cust_dep_value : '' })
async function create() {
  busy.value = true; nfErr.value = ''
  const p = Object.fromEntries(Object.entries(nf).map(([k, v]) => [k, v === null || v === undefined ? '' : String(v)]))
  const { data: id, error } = await db.rpc('money_order_new_customer', { p })
  busy.value = false
  if (error) { nfErr.value = error.message; return }
  await navigateTo(`/money/${id}`)
}
async function fromBid(bid: string) {
  busy.value = true; err.value = ''
  const { data: id, error } = await db.rpc('money_order_from_bid', { p_bid: bid })
  busy.value = false
  if (error) { err.value = error.message; return }
  await navigateTo(`/money/${id}`)
}
async function savePct(ap: string) {
  busy.value = true; pctMsg[ap] = ''
  const { error } = await db.rpc('dealer_deposit_set', { p_ap: ap, p_pct: Number(pct[ap]) })
  busy.value = false
  pctMsg[ap] = error ? error.message : 'Saved'
}
async function saveSettings() {
  busy.value = true; sMsg.value = ''
  const p = Object.fromEntries(['cust_dep_mode', 'cust_dep_value', 'booking_default', 'dealer_dep_days', 'balance_before_eta', 'near_days', 'normal_extra_jpy', 'my_account'].map((k) => [k, sf[k] === null || sf[k] === undefined ? '' : String(sf[k])]))
  for (const k of ['cust_dep_value', 'booking_default', 'dealer_dep_days', 'balance_before_eta', 'near_days', 'normal_extra_jpy']) if (p[k] === '') delete p[k]
  const { error } = await db.rpc('money_settings_save', { p })
  busy.value = false
  sMsg.value = error ? error.message : 'Saved'
  if (!error) await load().catch(() => {})
}
onMounted(async () => { try { await load(); await loadDealers() } catch (e: any) { err.value = omMissing(e) ? OM_NOT_READY : e.message } finally { loading.value = false } })
</script>
