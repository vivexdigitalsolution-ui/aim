<template>
  <div>
    <h1>Docket review</h1>
    <p class="sub">Choose one docket for a group of the same car. Cars listed now and new ones follow it.</p>
    <div class="dtabs" role="tablist">
      <button v-for="t in TABS" :key="t.k" type="button" role="tab" :aria-selected="tab === t.k" :class="{ on: tab === t.k }" @click="open(t.k)">{{ t.label }}<template v-if="t.k === 'saved' && savedCount != null"> ({{ savedCount }})</template></button>
    </div>
    <DocketSingles v-if="tab === 'single'" />
    <!-- kept while another tab is open, so the cars are not loaded again -->
    <DocketGroups v-show="tab !== 'single'" v-if="groupsOpened" :view="tab === 'saved' ? 'saved' : 'groups'" @saved-count="savedCount = $event" />
  </div>
</template>

<script setup lang="ts">
const route = useRoute(), router = useRouter()
const TABS = [{ k: 'group', label: 'By car group' }, { k: 'single', label: 'Single cars to check' }, { k: 'saved', label: 'Saved choices' }] as const
type Tab = (typeof TABS)[number]['k']
const tab = ref<Tab>(TABS.some((t) => t.k === route.query.tab) ? route.query.tab as Tab : 'group')
const groupsOpened = ref(tab.value !== 'single'), savedCount = ref<number | null>(null)
function open(k: Tab) { tab.value = k; if (k !== 'single') groupsOpened.value = true; router.replace({ query: k === 'group' ? {} : { tab: k } }) }
</script>

<style scoped>
.dtabs { display: flex; gap: 4px; border-bottom: 1px solid var(--line); margin-bottom: 14px; overflow-x: auto; }
.dtabs button { flex: none; background: none; border: 0; border-bottom: 3px solid transparent; min-height: 44px; padding: 0 12px; color: var(--mu); font-weight: 600; cursor: pointer; white-space: nowrap; }
.dtabs button.on { color: var(--tx); border-bottom-color: var(--ac); }
</style>
