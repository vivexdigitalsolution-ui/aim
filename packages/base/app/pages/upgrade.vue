<template>
  <div>
    <h1>Plans</h1>
    <p class="sub">You are on the <b>{{ planLabel(planNow) }}</b> plan<template v-if="ends && !onTrial"> until <b>{{ day(ends) }}</b></template>.</p>

    <LockedCard v-if="need" :feature="need" style="margin-bottom: 14px" />

    <div v-if="onTrial" class="trial">
      <b>Your {{ planLabel(planNow) }} trial: {{ daysLeft }} {{ daysLeft === 1 ? 'day' : 'days' }} left.</b> It ends on {{ day(ends) }}<template v-if="rules?.trial_end === 'suspend'">. Subscribe before it ends, or your account is suspended.</template><template v-else>, then you move to Free.</template> Nothing is charged.
    </div>

    <div v-if="renewSoon" class="trial">Your {{ planLabel(planNow) }} plan ends on {{ day(ends) }}. Renew now and the new time is added after it, so nothing is lost.</div>

    <div v-if="bestPct > 0" class="seg" role="group" aria-label="Monthly or yearly">
      <button type="button" :class="{ on: period === 'month' }" :aria-pressed="period === 'month'" @click="period = 'month'">Monthly</button>
      <button type="button" :class="{ on: period === 'year' }" :aria-pressed="period === 'year'" @click="period = 'year'">Yearly<span class="save">Save up to {{ bestPct }}%</span></button>
    </div>

    <div class="grid plans">
      <div v-for="t in shownPlans" :key="t.id" class="card plan" :class="{ cur: planNow === t.id, hot: t.recommended }">
        <div v-if="t.recommended" class="ribbon">Recommended</div>
        <div class="row"><h2>{{ t.name }}</h2>
          <span v-if="planNow === t.id" class="chip ac">{{ onTrial ? 'your trial' : 'your plan' }}</span></div>
        <template v-if="t.price_month > 0">
          <div v-if="period === 'year'" class="price">RM{{ money(t.price_year) }} <small class="muted">a year<template v-if="taxNote"> · {{ taxNote }}</template></small></div>
          <template v-else-if="firstPeriod(t)">
            <div class="price">RM{{ money(firstPeriod(t)!.price) }} <small class="muted">for your first {{ firstPeriod(t)!.months }} months<template v-if="taxNote"> · {{ taxNote }}</template></small></div>
            <div class="muted small">Then RM{{ money(monthPrice(t)) }} a month</div>
          </template>
          <div v-else class="price">RM{{ money(monthPrice(t)) }} <small class="muted">a month<template v-if="taxNote"> · {{ taxNote }}</template></small></div>
          <div v-if="period === 'year' && saving(t) > 0" class="savebox"><b>Save RM{{ money(saving(t)) }}</b> a year<span class="muted"> · RM{{ twoDec(t.price_year / 12) }} a month<template v-if="freeMonths(t) >= 1"> · {{ freeMonths(t) }} months free</template></span></div>
          <div v-else-if="yearly && saving(t) > 0" class="muted small">or RM{{ money(t.price_year) }} a year: save RM{{ money(saving(t)) }}</div>
        </template>
        <div v-else class="price">RM0</div>
        <ul>
          <li v-for="f in lines(t)" :key="f.text" :class="{ off: !f.on }">{{ f.text }}</li>
        </ul>
        <div v-if="t.id !== 'free' && rules?.renewal_needs_car" class="need">To renew: buy at least {{ carWords(rules.cars_needed) }} with us in each period. <template v-if="rules.no_car_action === 'suspend'">If you do not, the account is suspended when the period ends.</template> You are never stopped inside a period you paid for.</div>
        <div class="grow" />
        <button v-if="renewBlocked && t.id !== 'free' && sold(t.id)" type="button" class="btn" disabled>Renew · opens after {{ carWords(renewal!.cars_needed - renewal!.cars) }}</button>
        <template v-else-if="t.id !== 'free' && sold(t.id) && (rank(t.id) > rank(planNow) || (planNow === t.id && (onTrial || renewSoon || rules?.renewal_needs_car)))">
          <PayOnline :plan="t" :period="period" :ghost="!t.recommended" :label="firstPeriod(t) ? `Subscribe · RM${money(firstPeriod(t)!.price)} for ${firstPeriod(t)!.months} months` : planNow === t.id ? `Renew ${t.name}` : undefined" />
          <div v-if="planNow !== 'free' && !onTrial && rank(t.id) > rank(planNow)" class="muted small">We take your unused {{ planLabel(planNow) }} time off the price.</div>
          <AskUs :plan="t" :period="period" :keep="planNow === t.id" :ghost="online || !t.recommended" :label="planNow === t.id ? `Keep ${t.name} — ask us on WhatsApp` : undefined" />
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
const period = ref<'month' | 'year'>('year')
const db = useDb()
const { rules, renewal, sold, yearly, monthPrice, firstPeriod, renewBlocked, carWords, taxNote, load, onTrial, daysLeft, endsAt: ends, day, money, whatsapp, online, renewSoon, planNow, planLabel, plans } = useMembership()
onMounted(load)
watchEffect(() => { if (!yearly.value) period.value = 'month' })
const shownPlans = computed(() => plans.value.filter((t) => sold(t.id) || planNow.value === t.id))

const FEATURES: Feature[] = ['feature_search', 'price_history', 'margin_tools', 'buy_list', 'priority_requests']
const need = computed(() => (FEATURES.includes(route.query.need as Feature) ? (route.query.need as Feature) : null))
const twoDec = (n: number) => Number(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
/** What paying for the year saves against paying every month. */
const saving = (t: Plan) => Math.max(0, Math.round((t.price_month * 12 - t.price_year) * 100) / 100)
const freeMonths = (t: Plan) => (t.price_month > 0 ? Math.floor((saving(t) / t.price_month) * 10) / 10 : 0)
const bestPct = computed(() => !yearly.value ? 0 : Math.max(0, ...shownPlans.value.filter((t) => t.price_month > 0).map((t) => Math.round((saving(t) / (t.price_month * 12)) * 100))))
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
.plans { grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); align-items: stretch; padding-top: 12px; }
.plan { display: flex; flex-direction: column; gap: 8px; min-width: 0; }
.plan .row { display: flex; justify-content: space-between; align-items: center; gap: 8px; }
.plan h2 { margin: 0; }
.cur:not(.hot) { border-color: var(--mu); }
.hot { border: 2px solid var(--ac); box-shadow: 0 0 0 4px var(--acbg), 0 10px 30px rgba(0, 0, 0, .18); position: relative; }
.ribbon { position: absolute; top: -12px; left: 50%; transform: translateX(-50%); background: var(--ac); color: var(--onac, #1a0b05); font-size: 11px; font-weight: 700; letter-spacing: .06em; text-transform: uppercase; border-radius: 20px; padding: 3px 12px; white-space: nowrap; }
.hot .price { font-size: 26px; }
.seg { display: inline-grid; grid-template-columns: 1fr 1fr; gap: 4px; padding: 4px; border: 1px solid var(--line); border-radius: 12px; margin-bottom: 18px; max-width: 100%; }
.seg button { display: flex; align-items: center; justify-content: center; gap: 8px; flex-wrap: wrap; padding: 8px 16px; border-radius: 9px; border: 0; background: transparent; color: var(--tx); font-weight: 600; cursor: pointer; }
.seg button.on { background: var(--ac); color: var(--onac, #1a0b05); }
.save { font-size: 11px; font-weight: 700; background: var(--okbg); color: var(--ok); border-radius: 20px; padding: 1px 8px; }
.seg button.on .save { background: rgba(0, 0, 0, .18); color: var(--onac, #1a0b05); }
.savebox { font-size: 13px; }
.savebox b { color: var(--ok); }
.price { font-size: 22px; font-weight: 600; }
.price small { font-size: 12px; font-weight: 400; }
.need { font-size: 13px; background: var(--acbg); border-radius: 10px; padding: 8px 12px; }
ul { margin: 4px 0 6px; padding: 0; list-style: none; display: grid; gap: 6px; font-size: 14px; }
li::before { content: '✓ '; color: var(--ac); font-weight: 700; }
li.off { color: var(--mu); }
li.off::before { content: '– '; color: var(--mu); font-weight: 400; }
.trial { border-radius: 10px; padding: 10px 14px; margin-bottom: 14px; background: var(--acbg); color: var(--tx); border: 1px solid var(--ac); font-size: 14px; }
@media (max-width: 760px) { .plans { grid-template-columns: 1fr; } .hot { order: -1; } }
</style>
