<template>
  <div>
    <h1>Pay for your plan</h1>
    <p class="sub">You pay on Billplz's secure page, by online banking (FPX) or card. Your bank or card details are never typed here.</p>

    <div v-if="loading" class="muted">Checking the price ...</div>
    <div v-else-if="blocked" class="card box">
      <p style="margin: 0">{{ blocked }}</p>
      <AskUs v-if="plan" :plan="plan" show-none />
      <NuxtLink to="/upgrade" class="btn ghost back">Back to plans</NuxtLink>
    </div>
    <div v-else-if="plan && q" class="card box">
      <div class="head"><h2>{{ plan.name }}</h2><span v-if="q.offer" class="chip ok">Launch offer</span></div>
      <div v-if="!yearly" class="switch">Paying {{ (q.months || 1) > 1 ? `the first ${q.months} months` : '1 month' }}.</div>
      <div v-else-if="!picked" class="seg" role="group" aria-label="How long">
        <button type="button" :class="{ on: period === 'month' }" :aria-pressed="period === 'month'" @click="pick('month')">Monthly<small>RM{{ money(plan.price_month) }}<template v-if="tax">&nbsp;{{ taxNote }}</template></small></button>
        <button type="button" :class="{ on: period === 'year' }" :aria-pressed="period === 'year'" @click="pick('year')">Yearly<small>RM{{ money(plan.price_year) }}<template v-if="tax">&nbsp;{{ taxNote }}</template></small><small v-if="saving > 0" class="sv">Save RM{{ money(saving) }}</small></button>
      </div>
      <div v-else class="switch">Paying {{ period === 'year' ? 'yearly' : 'monthly' }}.
        <button v-if="period === 'month' && saving > 0" type="button" class="link" @click="pick('year')">Switch to yearly and save RM{{ money(saving) }}</button>
        <button v-else-if="period === 'year'" type="button" class="link" @click="pick('month')">Switch to monthly</button>
      </div>
      <div v-if="q.offer" class="line"><span>List price</span><span>RM{{ money(period === 'year' ? plan.price_year : plan.price_month) }}</span></div>
      <template v-if="q.tax_on && q.tax_mode === 'add'">
        <div class="line"><span>{{ q.offer ? 'Launch offer price' : 'Price' }}</span><span>RM{{ money(q.base ?? 0) }}</span></div>
        <div class="line"><span>{{ q.tax_name }} {{ Number(q.tax_rate) }}%</span><span>RM{{ money(q.tax ?? 0) }}</span></div>
      </template>
      <template v-if="Number(q.credit) > 0">
        <div class="line"><span>{{ plan.name }} price<template v-if="q.tax_on && q.tax_mode === 'add'"> with {{ q.tax_name }}</template></span><span>RM{{ money(q.gross ?? 0) }}</span></div>
        <div class="line"><span>Credit for your unused {{ planLabel(q.now_plan || '') }} time</span><span>− RM{{ money(q.credit ?? 0) }}</span></div>
      </template>
      <div class="line"><span>You pay</span><b class="big">RM{{ money(q.amount) }}</b></div>
      <div v-if="q.upgrade" class="upnote">Your {{ planLabel(q.now_plan || '') }} plan ends today and {{ plan.name }} starts today. The time you already paid for but have not used is taken off the price.</div>
      <div v-if="q.credit_exceeds" class="err" role="alert">The unused {{ planLabel(q.now_plan || '') }} time you paid for (RM{{ money(q.credit ?? 0) }}) is worth more than {{ period === 'year' ? 'a year' : (q.months || 1) > 1 ? `${q.months} months` : 'a month' }} of {{ plan.name }}. Choose a longer period, or ask us on WhatsApp.</div>
      <div v-if="q.tax_on && q.tax_mode === 'included'" class="line"><span>Includes {{ q.tax_name }} {{ Number(q.tax_rate) }}%</span><span>RM{{ money(q.tax ?? 0) }}</span></div>
      <div class="line"><span>{{ q.starts_now ? 'Starts' : 'Starts after your current time' }}</span><span>{{ q.starts_now ? 'today' : day(q.from) }}</span></div>
      <div class="line"><span>Runs to</span><span>{{ day(q.to) }}</span></div>
      <div v-if="!q.online" class="muted small">Online payment is not open yet. Please ask us on WhatsApp.</div>
      <div v-if="err" class="err" role="alert">{{ err }}</div>
      <button type="button" class="btn paybtn" :disabled="busy || !q.online || q.credit_exceeds" @click="pay">{{ busy ? 'Opening Billplz ...' : `Pay RM${money(q.amount)} with Billplz` }}</button>
      <AskUs :plan="plan" ghost label="Ask us on WhatsApp instead" />
      <details class="refund"><summary>Refunds</summary><ul><li v-for="r in REFUND_POINTS" :key="r">{{ r }}</li></ul></details>
      <p class="muted small" style="margin: 0">Time you have already paid for is never lost: a renewal is added after it. After paying you come back here and your plan is switched on. Billplz also emails you a receipt.</p>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { Quote } from '../composables/useMembership'

const route = useRoute()
const { yearly, quote, startPayment, load, plans, day, money, tax, taxNote, planLabel } = useMembership()
const plan = computed(() => plans.value.find((p) => p.id === route.query.plan && p.id !== 'free'))
const picked = ref(route.query.period === 'month' || route.query.period === 'year')     // the Plans page already asked: show a small switch instead of two big boxes
const period = ref<'month' | 'year'>(route.query.period === 'month' ? 'month' : 'year')
const saving = computed(() => (plan.value ? Math.max(0, Math.round((plan.value.price_month * 12 - plan.value.price_year) * 100) / 100) : 0))
const q = ref<Quote | null>(null)
const loading = ref(true), busy = ref(false), err = ref(''), blocked = ref('')

async function pick(p: 'month' | 'year') {
  period.value = p; err.value = ''
  try { q.value = await quote(plan.value!.id, p) } catch (e: any) { blocked.value = e.message }
}
async function pay() {
  busy.value = true; err.value = ''
  try { location.href = await startPayment(plan.value!.id, period.value) }
  catch (e: any) { err.value = e.message; busy.value = false }
}
onMounted(async () => {
  await load()
  if (!plan.value) { await navigateTo('/upgrade'); return }
  if (!yearly.value) period.value = 'month'
  await pick(period.value)
  loading.value = false
})
</script>

<style scoped>
.box { display: grid; gap: 12px; max-width: 460px; min-width: 0; }
.head { display: flex; justify-content: space-between; align-items: center; gap: 8px; }
.head h2 { margin: 0; }
.seg { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.seg button { display: grid; gap: 2px; justify-items: center; padding: 10px; border-radius: 10px; border: 1px solid var(--line); background: transparent; color: var(--tx); cursor: pointer; font-weight: 600; }
.seg button small { font-weight: 400; color: var(--mu); }
.seg button.on { border-color: var(--ac); background: var(--acbg); }
.line { display: flex; justify-content: space-between; gap: 14px; border-top: 1px solid var(--line); padding-top: 8px; font-size: 14px; }
.line span:first-child { color: var(--mu); }
.big { font-size: 22px; }
.sv { color: var(--ok) !important; font-weight: 700 !important; }
.switch { font-size: 14px; color: var(--mu); }
.upnote { font-size: 13px; color: var(--mu); background: var(--acbg); border-radius: 10px; padding: 8px 12px; }
.link { background: none; border: 0; padding: 0; color: var(--ac); font: inherit; text-decoration: underline; cursor: pointer; text-align: left; }
.paybtn { height: auto; min-height: 44px; }
.back { display: flex; align-items: center; justify-content: center; text-decoration: none; min-height: 40px; }
.refund { font-size: 13px; color: var(--mu); }
.refund summary { cursor: pointer; color: var(--tx); }
.refund ul { margin: 6px 0 0; padding-left: 18px; display: grid; gap: 4px; }
</style>
