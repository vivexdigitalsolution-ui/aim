<template>
  <div class="om demo">
    <div class="banner" role="note"><b>DEMO</b><span>Sample cars, sample bids and a sample dealer. Nothing here touches a real dealer, car or price. It starts again each time you open it.</span>
      <span class="grow" /><span class="seg" role="group" aria-label="Which app to show"><button type="button" :class="{ on: look === 'aim' }" @click="setLook('aim')">AIM</button><button type="button" :class="{ on: look === 'lite' }" @click="setLook('lite')">Lite</button></span></div>
    <h1>{{ look === 'aim' ? 'AIM for AP holders' : 'PAW-J Partner (Lite)' }}</h1>
    <p class="sub">Show a dealer how it works. Sample dealer: <b>Demo Motors Sdn Bhd</b>.</p>
    <div class="tabs" role="tablist">
      <button v-for="t in tabs" :key="t.key" type="button" role="tab" :class="{ on: tab === t.key }" :aria-selected="tab === t.key" @click="tab = t.key">{{ t.label }}<span v-if="t.key === 'orders' && orders.length" class="n">{{ orders.length }}</span></button>
    </div>

    <div v-if="tab === 'cars'" class="card" aria-label="Auction cars">
      <h2>Cars at auction this week</h2>
      <p class="muted small">Cars from the Japanese auctions, with the price a dealer is likely to need. Tap a car to see it and place a sample bid.</p>
      <div class="cargrid">
        <button v-for="c in cars" :key="c.id" type="button" class="car" @click="open(c)">
          <span class="photo" :style="{ background: c.tone }">{{ c.make.slice(0, 1) }}</span>
          <span class="meta"><b>{{ c.year }} {{ c.make }} {{ c.model }}</b><span class="muted small">Grade {{ c.grade }} · {{ c.km.toLocaleString() }} km · {{ c.auction }}</span>
            <span class="small">Start ¥{{ c.start.toLocaleString() }}</span></span>
        </button>
      </div>
    </div>

    <div v-if="tab === 'car' && car" class="card" aria-label="Car">
      <button type="button" class="btn ghost sm" @click="tab = 'cars'">← All cars</button>
      <h2 style="margin-top: 10px">{{ car.year }} {{ car.make }} {{ car.model }}</h2>
      <p class="muted small">Grade {{ car.grade }} · {{ car.km.toLocaleString() }} km · {{ car.auction }} · auction in {{ car.days }} days</p>
      <div class="omtiles">
        <div class="omtile"><b>¥{{ car.low.toLocaleString() }} – ¥{{ car.high.toLocaleString() }}</b><span>usual winning price</span></div>
        <div class="omtile" data-tone="warn"><b>¥{{ car.rec.toLocaleString() }}</b><span>suggested bid</span></div>
        <div class="omtile"><b>{{ car.sales }}</b><span>similar cars sold</span></div>
      </div>
      <div class="omrow" style="margin: 10px 0">
        <label class="f">Your bid (¥)<input v-model.number="bid" type="number" inputmode="numeric" aria-label="Your sample bid" /></label>
        <button type="button" class="btn omb" :disabled="!bid || placed.has(car.id)" @click="place">{{ placed.has(car.id) ? 'Sample bid placed' : 'Place sample bid' }}</button>
      </div>
      <div class="est" aria-label="Estimate">
        <h3>What it costs to land in Malaysia (sample figures)</h3>
        <div class="omline"><span>Bid ¥{{ (bid || 0).toLocaleString() }} at RM {{ rate }} per ¥100</span><b>{{ rm(bidRm) }}</b></div>
        <div class="omline"><span>Auction and service fees</span><b>{{ rm(fees) }}</b></div>
        <div class="omline"><span>Shipping to Port Klang</span><b>{{ rm(ship) }}</b></div>
        <div class="omline"><span>Import duty and tax</span><b>{{ rm(duty) }}</b></div>
        <div class="omline total"><span>Landed cost</span><b>{{ rm(total) }}</b></div>
        <template v-if="look === 'aim'">
          <div class="omline"><span>Typical Malaysian market price</span><b>{{ rm(car.market) }}</b></div>
          <div class="omline"><span>Margin</span><b :class="margin >= 0 ? 'okc' : 'badc'">{{ rm(margin) }}</b></div>
        </template>
      </div>
    </div>

    <div v-if="tab === 'orders'" class="card" aria-label="My orders">
      <h2>My bid orders</h2>
      <p v-if="!orders.length" class="muted small">No sample bid yet. Open a car and place one.</p>
      <div v-for="o in orders" :key="o.id" class="order">
        <div class="omline"><span><b>{{ o.title }}</b><br /><span class="muted small">Bid ¥{{ o.bid.toLocaleString() }}</span></span><span class="chip ac">{{ steps[o.step] }}</span></div>
        <ol class="steps" aria-label="Order steps"><li v-for="(s, i) in steps" :key="s" :class="{ done: i < o.step, now: i === o.step }"><i /><span>{{ s }}</span></li></ol>
        <button v-if="o.step < steps.length - 1" type="button" class="btn ghost sm" @click="o.step++">Move to the next step (demo)</button>
      </div>
      <p class="muted small" style="margin-top: 10px">A real dealer sees each step as our team does it, with payments, invoices and shipping details.</p>
    </div>

    <div v-if="tab === 'join'" class="card" aria-label="How to join">
      <h2>How a dealer joins</h2>
      <ol class="how"><li>Sign up with your invite link.</li><li>Our team checks and activates the account.</li><li>Choose cars, place bids and follow each order step by step.</li><li>We buy, ship and deliver. You pay the company only.</li></ol>
      <NuxtLink to="/" class="btn omb">Back to my invite links</NuxtLink>
    </div>
  </div>
</template>

<script setup lang="ts">
// Marketing and distributor demo: fixed sample data in this page only. It never reads or writes the database.
const look = ref<'aim' | 'lite'>('aim')
const tab = ref('cars')
const tabs = computed(() => [{ key: 'cars', label: 'Cars' }, { key: 'car', label: 'Bid and cost' }, { key: 'orders', label: 'My orders' }, { key: 'join', label: 'How to join' }])
const steps = ['Bid placed', 'Won', 'Paid', 'Shipped', 'Arrived at port', 'Delivered']
const rate = 3.1
const cars = [
  { id: 1, make: 'Toyota', model: 'Alphard', year: 2021, grade: '4.5', km: 28000, auction: 'USS Tokyo', start: 3_200_000, low: 3_700_000, high: 4_000_000, rec: 3_850_000, sales: 14, market: 268_000, days: 3, tone: '#3b2a22' },
  { id: 2, make: 'Honda', model: 'Vezel', year: 2022, grade: '4', km: 19000, auction: 'HAA Kobe', start: 1_300_000, low: 1_650_000, high: 1_800_000, rec: 1_720_000, sales: 22, market: 118_000, days: 4, tone: '#22303b' },
  { id: 3, make: 'Nissan', model: 'Serena', year: 2020, grade: 'R', km: 41000, auction: 'JU Nagoya', start: 700_000, low: 900_000, high: 1_050_000, rec: 980_000, sales: 9, market: 78_000, days: 2, tone: '#2a3b22' },
  { id: 4, make: 'Mazda', model: 'CX-5', year: 2021, grade: '4', km: 33000, auction: 'USS Osaka', start: 1_500_000, low: 1_850_000, high: 2_000_000, rec: 1_900_000, sales: 17, market: 132_000, days: 5, tone: '#3b2231' },
  { id: 5, make: 'Toyota', model: 'Harrier', year: 2022, grade: '4.5', km: 15000, auction: 'USS Nagoya', start: 2_800_000, low: 3_300_000, high: 3_550_000, rec: 3_400_000, sales: 11, market: 235_000, days: 3, tone: '#3b3822' },
  { id: 6, make: 'Suzuki', model: 'Jimny', year: 2021, grade: '4', km: 22000, auction: 'TAA Kinki', start: 1_450_000, low: 1_700_000, high: 1_850_000, rec: 1_760_000, sales: 8, market: 128_000, days: 6, tone: '#223b35' },
]
type Car = (typeof cars)[number]
const car = ref<Car | null>(null)
const bid = ref(0)
const placed = reactive(new Set<number>())
const orders = reactive<{ id: number; title: string; bid: number; step: number }[]>([])
function open(c: Car) { car.value = c; bid.value = c.rec; tab.value = 'car' }
function place() {
  const c = car.value!; placed.add(c.id)
  orders.push({ id: c.id, title: `${c.year} ${c.make} ${c.model}`, bid: bid.value, step: 0 })
  tab.value = 'orders'
}
function setLook(l: 'aim' | 'lite') { look.value = l }
const rm = (n: number) => (n < 0 ? '-RM' : 'RM') + Math.abs(Math.round(n)).toLocaleString('en-US')
const bidRm = computed(() => (bid.value || 0) * rate / 100)
const fees = computed(() => 1_200 + bidRm.value * 0.01)
const ship = 2_800
const duty = computed(() => bidRm.value * 0.62)
const total = computed(() => bidRm.value + fees.value + ship + duty.value)
const margin = computed(() => (car.value?.market || 0) - total.value)
</script>

<style scoped>
.banner { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; background: rgba(232, 182, 74, .14); border: 1px solid #e8b64a; color: #e8b64a; border-radius: 12px; padding: 8px 12px; margin-bottom: 14px; font-size: 14px; }
.banner b { color: #ffd98a; letter-spacing: .06em; } .grow { flex: 1; }
.seg { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.seg button { background: none; border: 0; color: var(--mu); padding: 6px 14px; font: inherit; cursor: pointer; min-height: 36px; }
.seg button.on { background: var(--ac); color: var(--onac, #1a0b05); }
.tabs { display: flex; gap: 6px; flex-wrap: wrap; margin-bottom: 14px; }
.tabs button { background: var(--s1); color: var(--mu); border: 1px solid var(--line); border-radius: 10px; padding: 8px 14px; font: inherit; cursor: pointer; min-height: 40px; }
.tabs button.on { background: var(--ac); color: var(--onac, #1a0b05); border-color: var(--ac); }
.tabs .n { margin-left: 6px; font-size: 11px; background: var(--ac); color: #1a0b05; border-radius: 20px; padding: 1px 6px; }
.tabs button.on .n { background: #1a0b05; color: var(--ac); }
.cargrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 10px; margin-top: 12px; }
.car { display: flex; gap: 12px; align-items: center; text-align: left; background: var(--s1); border: 1px solid var(--line); border-radius: 14px; padding: 10px; color: inherit; font: inherit; cursor: pointer; }
.car:hover { border-color: var(--ac); }
.photo { width: 64px; height: 64px; border-radius: 12px; display: grid; place-items: center; font-size: 26px; font-weight: 700; color: var(--ac); flex: none; }
.meta { display: grid; gap: 2px; min-width: 0; }
.est { margin-top: 14px; } .est h3 { font-size: 15px; margin: 0 0 6px; }
.total { border-top: 1px solid var(--line); font-weight: 700; }
.okc { color: var(--ok); } .badc { color: var(--bad); }
.order { padding: 10px 0; border-top: 1px solid var(--line); } .order:first-of-type { border-top: 0; }
.steps { list-style: none; margin: 10px 0; padding: 0; display: flex; gap: 4px; overflow-x: auto; }
.steps li { flex: 1 0 70px; display: grid; justify-items: center; gap: 4px; font-size: 11px; color: var(--mu); text-align: center; }
.steps i { width: 14px; height: 14px; border-radius: 50%; border: 2px solid var(--line); background: var(--s1); }
.steps li.done i { background: var(--ok); border-color: var(--ok); } .steps li.done { color: var(--tx); }
.steps li.now i { border-color: var(--ac); box-shadow: 0 0 0 4px rgba(255, 122, 69, .25); } .steps li.now { color: var(--ac); }
.how { padding-left: 20px; line-height: 1.8; }
</style>
