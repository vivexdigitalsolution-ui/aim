<template>
  <div>
    <h1>My membership</h1>
    <p class="sub">{{ profile?.company_name }}</p>
    <div class="grid two">
      <div class="card">
        <div class="head"><h2>{{ planLabel(planNow) }}</h2>
          <span v-if="onTrial" class="chip warn">Trial · {{ daysLeft }} {{ daysLeft === 1 ? 'day' : 'days' }} left</span>
          <span v-else-if="planNow !== 'free' && source === 'paid'" class="chip ok">Paid</span>
          <span v-else-if="planNow !== 'free'" class="chip ac">Active</span>
          <span v-else class="chip">Free</span></div>
        <div v-if="planNow !== 'free'" class="line"><span>{{ endsAt ? 'Ends' : 'Runs' }}</span><span>{{ endsAt ? day(endsAt) : 'with no end date' }}</span></div>
        <div v-if="onTrial" class="line"><span>Then</span><span>Free</span></div>
        <div class="line"><span>Calculations</span><span>{{ calcText }}</span></div>
        <div class="line"><span>Sourcing requests</span><span>{{ current.sourcing_limit == null ? 'no limit' : current.sourcing_limit + ' open at a time' }}</span></div>
        <div class="line"><span>Your plan includes</span><span class="inc">{{ included }}</span></div>
        <AskUs v-if="onTrial" :plan="current" keep :label="`Keep ${current.name} — ask us on WhatsApp`" />
        <AskUs v-else-if="next" :plan="next" :label="`Upgrade to ${next.name} — ask us on WhatsApp`" />
        <NuxtLink to="/upgrade" class="btn ghost seeall">See all plans</NuxtLink>
      </div>

      <div class="card">
        <h2>Payments</h2>
        <p v-if="!payments.length" class="muted small" style="margin: 0">Nothing paid yet. When you pay, we record it here and your plan starts.</p>
        <div v-for="(p, i) in payments" :key="i" class="pay">
          <span><b>{{ planLabel(p.plan) }}</b> · {{ months(p) }}</span>
          <span class="amt">RM{{ money(p.amount) }} <span class="chip ok">Paid</span></span>
          <small class="muted">{{ day(p.received_on) }} · {{ METHODS[p.method] || p.method }} · plan runs to {{ day(p.period_to) }}</small>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { Feature, Plan } from '../composables/useAuth'
const db = useDb()
const { load, source, payments, onTrial, daysLeft, endsAt, day, money, planNow, planLabel, planOf, plans, profile } = useMembership()
onMounted(load)
const METHODS: Record<string, string> = { bank: 'bank transfer', cash: 'cash', cheque: 'cheque', other: 'other' }
const current = computed<Plan>(() => planOf(planNow.value))
const next = computed(() => [...plans.value].sort((a, b) => a.sort - b.sort).find((p) => p.sort > current.value.sort && p.id !== 'free'))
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
