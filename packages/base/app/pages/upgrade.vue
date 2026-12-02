<template>
  <div>
    <h1>Plans</h1>
    <p class="sub">You are on the <b>{{ planLabel(planNow) }}</b> plan<template v-if="ends && !onTrial"> until <b>{{ day(ends) }}</b></template>.</p>

    <LockedCard v-if="need" :feature="need" style="margin-bottom: 14px" />

    <div v-if="onTrial" class="trial">
      <b>Your {{ planLabel(planNow) }} trial: {{ daysLeft }} {{ daysLeft === 1 ? 'day' : 'days' }} left.</b> It ends on {{ day(ends) }}, then you move to Free. Nothing is charged.
    </div>

    <div v-if="renewSoon" class="trial">Your {{ planLabel(planNow) }} plan ends on {{ day(ends) }}. Renew now and the new time is added after it, so nothing is lost.</div>

    <div class="grid plans">
      <div v-for="t in plans" :key="t.id" class="card plan" :class="{ cur: planNow === t.id, rec: t.recommended && planNow !== t.id }">
        <div class="row"><h2>{{ t.name }}</h2>
          <span v-if="planNow === t.id" class="chip ac">{{ onTrial ? 'your trial' : 'your plan' }}</span>
          <span v-else-if="t.recommended" class="chip ok">Recommended</span></div>
        <div v-if="t.price_month > 0" class="price">RM{{ money(t.price_month) }} <small class="muted">a month · RM{{ money(t.price_year) }} a year<template v-if="taxNote"> · {{ taxNote }}</template></small></div>
        <div v-else class="price">RM0</div>
        <ul>
          <li v-for="f in lines(t)" :key="f.text" :class="{ off: !f.on }">{{ f.text }}</li>
        </ul>
        <div class="grow" />
        <template v-if="t.id !== 'free' && (rank(t.id) > rank(planNow) || (planNow === t.id && (onTrial || renewSoon)))">
          <PayOnline :plan="t" :label="planNow === t.id ? `Renew ${t.name}` : undefined" />
          <AskUs :plan="t" :keep="planNow === t.id" :ghost="online || !t.recommended" :label="planNow === t.id ? `Keep ${t.name} — ask us on WhatsApp` : undefined" />
        </template>
      </div>
    </div>
    <p class="muted small" style="margin-top: 14px">
      <template v-if="online">Pay online with FPX or card, or ask us on WhatsApp.</template>
      <template v-else-if="whatsapp">Online payment is coming. For now we confirm your plan and record your payment by hand, usually the same day.</template>
      <template v-else>To change your plan, contact the team. Online payment is coming.</template>
      <NuxtLink to="/my-plan" class="ac"> My membership</NuxtLink>
    </p>
  </div>
</template>

<script setup lang="ts">
import type { Plan, Feature } from '../composables/useAuth'

const route = useRoute()
const db = useDb()
const { taxNote, load, onTrial, daysLeft, endsAt: ends, day, money, whatsapp, online, renewSoon, planNow, planLabel, plans } = useMembership()
onMounted(load)

const FEATURES: Feature[] = ['feature_search', 'price_history', 'margin_tools', 'buy_list', 'priority_requests']
const need = computed(() => (FEATURES.includes(route.query.need as Feature) ? (route.query.need as Feature) : null))
const rank = (id: string) => plans.value.find((p) => p.id === id)?.sort ?? 0

const limits = ref<Record<string, { period: string; uses: number }>>({})
onMounted(async () => {
  const { data } = await db.from('calculator_limits').select('tier, period, uses')
  for (const l of (data || []) as any[]) limits.value[l.tier] = l
})
const WORDS: Record<Feature, string> = {
  feature_search: 'Feature tags, seat colour and search by feature', price_history: 'Full past sale prices', margin_tools: 'Margin tools and market explorer',
  buy_list: 'Your own buy list and new car alerts', priority_requests: 'Priority and pre-sold car requests',
}
function lines(t: Plan) {
  const l = limits.value[t.id]
  const calc = !l ? [] : l.period === 'unlimited' ? [{ text: 'Unlimited calculations', on: true }] : [{ text: `${l.uses} calculation${l.uses === 1 ? '' : 's'} ${l.period === 'once' ? 'in total' : 'a ' + l.period}`, on: true }]
  return [
    { text: 'Car listings with photos and bidding', on: true }, ...calc,
    { text: t.sourcing_limit == null ? 'Unlimited car sourcing requests' : `${t.sourcing_limit} car sourcing request${t.sourcing_limit === 1 ? '' : 's'}`, on: true },
    ...FEATURES.map((k) => ({ text: WORDS[k], on: t.features.includes(k) })),
  ]
}
</script>

<style scoped>
.plans { grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); align-items: stretch; }
.plan { display: flex; flex-direction: column; gap: 8px; min-width: 0; }
.plan .row { display: flex; justify-content: space-between; align-items: center; gap: 8px; }
.plan h2 { margin: 0; }
.cur { border-color: var(--ac); }
.rec { border-color: var(--ok); }
.price { font-size: 22px; font-weight: 600; }
.price small { font-size: 12px; font-weight: 400; }
ul { margin: 4px 0 6px; padding: 0; list-style: none; display: grid; gap: 6px; font-size: 14px; }
li::before { content: '✓ '; color: var(--ac); font-weight: 700; }
li.off { color: var(--mu); }
li.off::before { content: '– '; color: var(--mu); font-weight: 400; }
.trial { border-radius: 10px; padding: 10px 14px; margin-bottom: 14px; background: var(--acbg); color: var(--tx); border: 1px solid var(--ac); font-size: 14px; }
@media (max-width: 760px) { .plans { grid-template-columns: 1fr; } }
</style>
