<template>
  <div class="card locked">
    <span class="chip ac"><svg class="lkic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5" y="11" width="14" height="9" rx="2" /><path d="M8 11V8a4 4 0 0 1 8 0v3" /></svg>{{ plan ? plan.name + ' plan' : 'A paid plan' }}</span>
    <h2>{{ info.title }}</h2>
    <p class="muted" style="margin: 0">{{ info.text }}<template v-if="plan && plan.price_month > 0"> It is part of {{ plan.name }}, RM{{ money(plan.price_month) }} a month.</template></p>
    <div class="acts">
      <PayOnline v-if="plan" :plan="plan" />
      <AskUs v-if="plan" :plan="plan" :ghost="online" show-none />
      <NuxtLink to="/upgrade" class="btn ghost seeall">See all plans</NuxtLink>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { Feature } from '../composables/useAuth'
const props = defineProps<{ feature: Feature }>()
const { planWith, money, load, online } = useMembership()
onMounted(load)
const plan = computed(() => planWith(props.feature))
const WORDS: Record<Feature, { title: string; text: string }> = {
  feature_search: { title: 'Find cars by what is on them', text: 'Search by sunroof, leather, seat colour and more.' },
  price_history: { title: 'See what cars really sold for', text: 'Full past sale prices for every model.' },
  margin_tools: { title: 'See your margin before you bid', text: 'Import cost, the Malaysian market price and the market explorer.' },
  buy_list: { title: 'Get alerts when your cars come up', text: 'Save what you buy. We tell you when a matching car is listed.' },
  priority_requests: { title: 'Have your requests answered first', text: 'Priority and pre-sold car requests.' },
}
const info = computed(() => WORDS[props.feature])
</script>

<style scoped>
.locked { display: grid; gap: 10px; justify-items: start; }
.locked h2 { margin: 0; }
.lkic { width: 13px; height: 13px; flex: none; }
.acts { display: grid; gap: 8px; width: 100%; max-width: 360px; }
.seeall { display: flex; align-items: center; justify-content: center; text-decoration: none; min-height: 40px; }
</style>
