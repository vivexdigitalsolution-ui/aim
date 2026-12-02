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
      <div class="seg" role="group" aria-label="How long">
        <button type="button" :class="{ on: period === 'month' }" :aria-pressed="period === 'month'" @click="pick('month')">Monthly<small>RM{{ money(plan.price_month) }}<template v-if="tax">&nbsp;{{ taxNote }}</template></small></button>
        <button type="button" :class="{ on: period === 'year' }" :aria-pressed="period === 'year'" @click="pick('year')">Yearly<small>RM{{ money(plan.price_year) }}<template v-if="tax">&nbsp;{{ taxNote }}</template></small></button>
      </div>
      <div v-if="q.offer" class="line"><span>List price</span><span>RM{{ money(period === 'year' ? plan.price_year : plan.price_month) }}</span></div>
      <template v-if="q.tax_on && q.tax_mode === 'add'">
        <div class="line"><span>{{ q.offer ? 'Launch offer price' : 'Price' }}</span><span>RM{{ money(q.base ?? 0) }}</span></div>
        <div class="line"><span>{{ q.tax_name }} {{ Number(q.tax_rate) }}%</span><span>RM{{ money(q.tax ?? 0) }}</span></div>
      </template>
      <div class="line"><span>You pay</span><b class="big">RM{{ money(q.amount) }}</b></div>
      <div v-if="q.tax_on && q.tax_mode === 'included'" class="line"><span>Includes {{ q.tax_name }} {{ Number(q.tax_rate) }}%</span><span>RM{{ money(q.tax ?? 0) }}</span></div>
      <div class="line"><span>{{ q.starts_now ? 'Starts' : 'Starts after your current time' }}</span><span>{{ q.starts_now ? 'today' : day(q.from) }}</span></div>
      <div class="line"><span>Runs to</span><span>{{ day(q.to) }}</span></div>
      <div v-if="!q.online" class="muted small">Online payment is not open yet. Please ask us on WhatsApp.</div>
      <div v-if="err" class="err" role="alert">{{ err }}</div>
      <button type="button" class="btn paybtn" :disabled="busy || !q.online" @click="pay">{{ busy ? 'Opening Billplz ...' : `Pay RM${money(q.amount)} with Billplz` }}</button>
      <AskUs :plan="plan" ghost label="Ask us on WhatsApp instead" />
      <details class="refund"><summary>Refunds</summary><ul><li v-for="r in REFUND_POINTS" :key="r">{{ r }}</li></ul></details>
      <p class="muted small" style="margin: 0">Time you have already paid for is never lost: a renewal is added after it. After paying you come back here and your plan is switched on. Billplz also emails you a receipt.</p>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { Quote } from '../composables/useMembership'

const route = useRoute()
const { quote, startPayment, load, plans, day, money, tax, taxNote } = useMembership()
const plan = computed(() => plans.value.find((p) => p.id === route.query.plan && p.id !== 'free'))
const period = ref<'month' | 'year'>('month')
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
  await pick('month')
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
.paybtn { height: auto; min-height: 44px; }
.back { display: flex; align-items: center; justify-content: center; text-decoration: none; min-height: 40px; }
.refund { font-size: 13px; color: var(--mu); }
.refund summary { cursor: pointer; color: var(--tx); }
.refund ul { margin: 6px 0 0; padding-left: 18px; display: grid; gap: 4px; }
</style>
