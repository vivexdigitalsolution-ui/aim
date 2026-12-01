<template>
  <div>
    <h1>Upgrade your plan</h1>
    <p class="sub">You are on the <b>{{ planLabel(planNow) }}</b> plan<template v-if="ends"> until <b>{{ ends }}</b></template>.</p>
    <div class="grid plans">
      <div v-for="t in plans" :key="t.id" class="card" :class="{ cur: planNow === t.id }">
        <div class="row"><h2>{{ t.name }}</h2><span v-if="planNow === t.id" class="chip ac">your plan</span><span v-else-if="t.recommended" class="chip ok">Recommended</span></div>
        <div v-if="t.price_month > 0" class="muted">RM{{ money(t.price_month) }} a month · RM{{ money(t.price_year) }} a year</div>
        <ul>
          <li v-for="f in lines(t)" :key="f">{{ f }}</li>
        </ul>
      </div>
    </div>
    <p class="muted small" style="margin-top: 14px">To change plan, contact the team. Plans are set by staff; payment inside the app comes later.</p>
  </div>
</template>

<script setup lang="ts">
import type { Plan, Feature } from '../../../../packages/base/app/composables/useAuth'

const { profile, planNow, planLabel, plans } = useAuth()
const ends = computed(() => (planNow.value !== 'free' && profile.value?.expires_at ? new Date(profile.value.expires_at).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' }) : ''))
const money = (n: number) => Number(n).toLocaleString('en-US')
const WORDS: Record<Feature, string> = {
  feature_search: 'Find by feature and seat colour', price_history: 'Full past sale prices', margin_tools: 'Margin tools and market explorer',
  buy_list: 'Your own buy list and alerts', priority_requests: 'Priority and pre-sold car requests',
}
const lines = (t: Plan) => ['Car listings with photos', ...(Object.keys(WORDS) as Feature[]).filter((k) => t.features.includes(k)).map((k) => WORDS[k]),
  t.sourcing_limit == null ? 'Car sourcing requests' : `${t.sourcing_limit} car sourcing request${t.sourcing_limit === 1 ? '' : 's'}`]
</script>

<style scoped>
.plans { grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); }
.cur { border-color: var(--ac); }
ul { margin: 10px 0 0; padding-left: 18px; color: var(--mu); display: grid; gap: 6px; }
@media (max-width: 760px) { .plans { grid-template-columns: 1fr; } }
</style>
