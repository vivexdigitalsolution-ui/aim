<template>
  <div class="legalpage">
    <header>
      <div class="who"><span class="mark">AIM</span><b>Auction Import Margin</b></div>
      <NuxtLink :to="back.to">{{ back.label }}</NuxtLink>
    </header>
    <main>
      <div><h1>{{ title }}</h1><p class="lead">{{ intro }}</p></div>
      <div class="draft">Draft: a summary of each part, still waiting for a lawyer's check. Parts in [brackets] are not decided yet. Version {{ LEGAL_VERSION }}.</div>
      <section v-for="(s, i) in sections" :key="s.title"><h2>{{ i + 1 }}. {{ s.title }}</h2><p>{{ s.text }}</p></section>
      <div class="also">{{ APP_ABOUT }}<br />See also our <NuxtLink :to="other.to">{{ other.label }}</NuxtLink>.</div>
    </main>
  </div>
</template>

<script setup lang="ts">
defineProps<{ title: string; intro: string; sections: LegalSection[]; other: { to: string; label: string } }>()
const { user } = useAuth()
const back = computed(() => (user.value ? { to: '/', label: 'Back to AIM' } : { to: '/login', label: 'Back to sign in' }))
</script>

<style scoped>
.legalpage { min-height: 100%; }
header { background: var(--s1); border-bottom: 1px solid var(--line); padding: 14px 20px; display: flex; flex-wrap: wrap; gap: 12px; justify-content: space-between; align-items: center; }
header a { color: var(--ac2); font-weight: 700; min-height: 44px; display: flex; align-items: center; }
.who { display: flex; gap: 10px; align-items: center; }
.mark { width: 38px; height: 38px; border-radius: 10px; background: var(--ac); color: var(--onac, #1a0b05); display: grid; place-items: center; font-weight: 800; font-size: 13px; }
main { max-width: 780px; margin: 0 auto; padding: 28px 20px 56px; display: flex; flex-direction: column; gap: 18px; }
h1 { font-size: 30px; }
.lead { color: #b9b9c4; margin-top: 8px; line-height: 1.6; }
.draft { background: var(--warnbg); color: var(--warn); border-radius: 12px; padding: 12px 16px; line-height: 1.5; }
h2 { font-size: 18px; margin-bottom: 6px; }
section p { color: #d6d6de; line-height: 1.65; }
.also { border-top: 1px solid var(--line); padding-top: 16px; color: var(--mu); line-height: 1.7; }
.also a { color: var(--ac2); }
</style>
