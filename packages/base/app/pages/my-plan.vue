<template>
  <div>
    <h1>My membership</h1>
    <p class="sub">{{ profile?.company_name }}</p>
    <div v-if="result" class="note" :class="result.kind" role="status">{{ result.text }}</div>
    <div v-if="renewSoon" class="note warn">Your {{ planLabel(planNow) }} plan ends on {{ day(endsAt) }}. Renew now and the new time is added after it, so nothing is lost.</div>
    <div v-if="waiting.length" class="card wait">
      <b>Payment waiting</b>
      <div v-for="w in waiting" :key="w.bill_id" class="line"><span>{{ planLabel(w.plan) }} · RM{{ money(w.amount) }}<template v-if="w.status === 'review'"> · we have it and are finishing it</template></span>
        <button v-if="w.status === 'pending'" type="button" class="btn ghost sm" :disabled="checking" @click="check(w.bill_id)">Check my payment</button></div>
    </div>
    <div v-if="carRule" class="card rule" :class="{ open: renewal!.can_renew }" aria-label="Renewal">
      <h2>{{ renewal!.can_renew ? 'Renewal is open' : `To renew: buy ${carWords(renewal!.cars_needed - renewal!.cars)} before ${day(renewal!.period_to)}` }}</h2>
      <div><b>{{ renewal!.cars }} of {{ renewal!.cars_needed }}</b> car{{ renewal!.cars_needed === 1 ? '' : 's' }} bought in this period, {{ day(renewal!.period_from) }} to {{ day(renewal!.period_to) }}.<span class="muted"> A won bid counts. A bid that is only placed does not.</span></div>
      <template v-if="renewal!.can_renew">
        <div>Next month: RM{{ money(monthPrice(current)) }}. To renew again after that, buy at least {{ carWords(renewal!.cars_needed) }} during that month.<template v-if="running"> If you do not pay by {{ day(renewal!.period_to) }}, you move to Free.</template></div>
        <PayOnline :plan="payPlan" period="month" label="Renew 1 month" />
        <AskUs :plan="payPlan" period="month" keep :ghost="online" label="Renew — ask us on WhatsApp" />
      </template>
      <template v-else>
        <div v-if="running && renewal!.no_car_action === 'suspend'">If no car is bought by {{ day(renewal!.period_to) }}, your account is suspended and you cannot sign in to the cars.</div>
        <NuxtLink to="/cars" class="btn seeall">Browse cars</NuxtLink>
        <button type="button" class="btn ghost" disabled>Renew · opens after {{ carWords(renewal!.cars_needed - renewal!.cars) }}</button>
        <AskUs :plan="payPlan" ghost label="Ask us on WhatsApp" />
      </template>
    </div>
    <div class="grid two">
      <div class="card">
        <div class="head"><h2>{{ planLabel(planNow) }}</h2>
          <span v-if="onTrial" class="chip warn">Trial · {{ daysLeft }} {{ daysLeft === 1 ? 'day' : 'days' }} left</span>
          <span v-else-if="planNow !== 'free' && source === 'paid'" class="chip ok">Paid</span>
          <span v-else-if="planNow !== 'free'" class="chip ac">Active</span>
          <span v-else class="chip">Free</span></div>
        <div v-if="planNow !== 'free'" class="line"><span>{{ endsAt ? 'Ends' : 'Runs' }}</span><span>{{ endsAt ? day(endsAt) : 'with no end date' }}</span></div>
        <div v-if="onTrial" class="line"><span>Then</span><span>{{ rules?.trial_end === 'suspend' ? 'Account suspended, unless you subscribe' : 'Free' }}</span></div>
        <div class="line"><span>Calculations</span><span>{{ calcText }}</span></div>
        <div class="line"><span>Sourcing requests</span><span>{{ current.sourcing_limit == null ? 'no limit' : current.sourcing_limit + ' open at a time' }}</span></div>
        <div class="line"><span>Your plan includes</span><span class="inc">{{ included }}</span></div>
        <template v-if="carRule" />
        <template v-else-if="onTrial || renewSoon">
          <PayOnline :plan="current" :label="firstPeriod(current) ? `Subscribe · RM${money(firstPeriod(current)!.price)} for ${firstPeriod(current)!.months} months` : onTrial ? `Keep ${current.name}` : `Renew ${current.name}`" />
          <AskUs :plan="current" keep :ghost="online" :label="`Keep ${current.name} — ask us on WhatsApp`" />
        </template>
        <template v-else-if="next">
          <div v-if="planNow !== 'free'" class="muted small">We take your unused {{ current.name }} time off the price.</div>
          <PayOnline :plan="next" :label="`Upgrade to ${next.name}`" />
          <AskUs :plan="next" :ghost="online" :label="`Upgrade to ${next.name} — ask us on WhatsApp`" />
        </template>
        <NuxtLink to="/upgrade" class="btn ghost seeall">See all plans</NuxtLink>
      </div>

      <div class="card">
        <h2>Payments</h2>
        <p v-if="!payments.length" class="muted small" style="margin: 0">Nothing paid yet. When you pay, we record it here and your plan starts.</p>
        <div v-for="(p, i) in payments" :key="i" class="pay">
          <span><b>{{ planLabel(p.plan) }}</b> · {{ months(p) }}</span>
          <span class="amt">RM{{ money(p.amount) }} <span class="chip ok">Paid</span></span>
          <small class="muted">{{ day(p.received_on) }} · {{ METHODS[p.method] || p.method }}<template v-if="p.receipt"> · receipt {{ p.receipt }}</template><template v-if="Number(p.tax) > 0"> · includes {{ p.tax_name }} RM{{ money(p.tax || 0) }}</template> · plan runs to {{ day(p.period_to) }}</small>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { Feature, Plan } from '../composables/useAuth'
const db = useDb()
const route = useRoute()
const { rules, renewal, monthPrice, firstPeriod, carWords, sold, load, source, payments, waiting, online, renewSoon, checkPayment, refresh, onTrial, daysLeft, endsAt, day, money, planNow, planLabel, planOf, plans, profile } = useMembership()
const result = ref<{ kind: string; text: string } | null>(null), checking = ref(false)

/** Back from Billplz, or "Check my payment": the server asks Billplz, and the plan is refreshed. */
async function check(billId: string) {
  checking.value = true; result.value = null
  try {
    const r = await checkPayment(billId)
    if (r.state === 'applied') { await refresh(); result.value = { kind: 'ok', text: `Payment received. Your ${planLabel(planNow.value)} plan runs to ${day(r.to || endsAt.value)}.` } }
    else if (r.state === 'review') result.value = { kind: 'warn', text: 'We received your payment and our team is finishing it. You do not need to pay again. We will contact you if we need anything.' }
    else if (r.state === 'unpaid') result.value = { kind: 'warn', text: 'We have not received this payment yet. If you did not finish paying, you were not charged. If you did pay, wait a minute and check again.' }
    else result.value = { kind: 'warn', text: 'We could not find that payment. If you were charged, please ask us on WhatsApp.' }
  } catch (e: any) { result.value = { kind: 'warn', text: e.message } }
  checking.value = false
}
onMounted(async () => {
  await load(true)
  const back = String(route.query['billplz[id]'] || route.query['billplz%5Bid%5D'] || '')
  const id = back || (route.query.pay === 'back' ? waiting.value[0]?.bill_id : '')
  if (id) await check(id)
})
const METHODS: Record<string, string> = { bank: 'bank transfer', cash: 'cash', cheque: 'cheque', other: 'other', online: 'paid online (Billplz)' }
const current = computed<Plan>(() => planOf(planNow.value))
const next = computed(() => [...plans.value].sort((a, b) => a.sort - b.sort).find((p) => p.sort > current.value.sort && p.id !== 'free' && sold(p.id)))
// the car condition applies once a period has been paid
const carRule = computed(() => !!renewal.value?.needs_car && !renewal.value.first)
const payPlan = computed<Plan>(() => (planNow.value !== 'free' ? current.value : planOf(rules.value?.plans_for_sale[0] || 'member')))
const running = computed(() => planNow.value !== 'free')
const NAMES: Record<Feature, string> = { feature_search: 'feature tags and seat colour', price_history: 'price history', margin_tools: 'margin tools', buy_list: 'buy list and alerts', priority_requests: 'priority requests' }
const included = computed(() => (current.value.features as Feature[]).map((f) => NAMES[f]).filter(Boolean).join(', ') || 'listings and bidding')
const limit = ref<{ period: string; uses: number } | null>(null)
onMounted(async () => { const { data } = await db.from('calculator_limits').select('period, uses').eq('tier', planNow.value).maybeSingle(); limit.value = data as any })
const calcText = computed(() => (!limit.value ? '' : limit.value.period === 'unlimited' ? 'no limit' : `${limit.value.uses} ${limit.value.period === 'once' ? 'in total' : 'a ' + limit.value.period}`))
function months(p: { period_from: string; period_to: string }) {
  const n = Math.round((new Date(p.period_to).getTime() - new Date(p.period_from).getTime()) / (30.44 * 86400000))
  return n >= 12 ? `${Math.round(n / 12)} year${n >= 24 ? 's' : ''}` : `${n || 1} month${n > 1 ? 's' : ''}`
}
</script>

<style scoped>
.note { border-radius: 10px; padding: 10px 14px; margin-bottom: 12px; font-size: 14px; border: 1px solid var(--line); }
.note.ok { background: var(--okbg); border-color: var(--ok); }
.note.warn { background: var(--acbg); border-color: var(--ac); }
.wait { display: grid; gap: 8px; margin-bottom: 12px; }
.rule { margin-bottom: 12px; max-width: 640px; border-color: var(--ac); font-size: 14px; }
.rule.open { border-color: var(--ok); }
.two { grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); align-items: start; }
.card { display: grid; gap: 10px; min-width: 0; }
.card h2 { margin: 0; }
.head { display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
.line { display: flex; justify-content: space-between; gap: 14px; border-top: 1px solid var(--line); padding-top: 8px; font-size: 14px; }
.line span:first-child { color: var(--mu); flex: none; }
.line .inc { text-align: right; min-width: 0; }
.pay { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 2px 10px; border-top: 1px solid var(--line); padding-top: 8px; font-size: 14px; }
.pay small { grid-column: 1 / -1; }
.amt { display: flex; gap: 6px; align-items: center; }
.seeall { display: flex; align-items: center; justify-content: center; text-decoration: none; min-height: 40px; }
</style>
