<template>
  <nav class="jpnav" :aria-label="t('Japan screens', '日本業務メニュー')">
    <!-- desktop: joined bar, same look as the English / 日本語 switch -->
    <div class="jpseg desk" role="group">
      <NuxtLink v-for="x in links" :key="x.to" :to="x.to" :class="{ on: route.path === x.to }" :aria-current="route.path === x.to ? 'page' : undefined">{{ x.label }}</NuxtLink>
    </div>
    <JpLang class="desk" />
    <!-- phone: the page name and one menu button on a single row -->
    <div class="mrow">
      <b class="mt">{{ cur }}</b>
      <button type="button" class="burger" :aria-expanded="open" :aria-label="t('Menu', 'メニュー')" @click="open = !open">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M4 7h16M4 12h16M4 17h16" /></svg>
      </button>
    </div>
    <div v-if="open" class="mpanel">
      <NuxtLink v-for="x in links" :key="x.to" :to="x.to" :class="{ on: route.path === x.to }" @click="open = false">{{ x.label }}</NuxtLink>
      <div class="mlang"><JpLang /></div>
    </div>
  </nav>
</template>

<script setup lang="ts">
const route = useRoute()
const { t } = useJp()
const { isAdmin } = useAuth()
const { canPath } = useAccess()
const allLinks = computed(() => [{ to: '/car-progress', label: t('Car progress', '車両進捗') }, { to: '/japan/port', label: t('Port', '港') }, { to: '/stock', label: t('Stock', '在庫') }, { to: '/japan/cash', label: t('Cash flow', '資金繰り') }, { to: '/japan/refunds', label: t('Refunds', '還付管理') }, { to: '/japan/estimate', label: t('Export estimate', '輸出費用見積') }, { to: '/japan/ports', label: t('Ports & shippers', '港・船会社') }, { to: '/japan/rates', label: t('Rates', '料金表') },
  ...(isAdmin.value ? [{ to: '/japan/boss', label: t('Boss view', '経営ビュー') }, { to: '/japan/commission', label: t('Commission setup', 'コミッション設定') }] : [])])
const links = computed(() => allLinks.value.filter((x) => canPath(x.to)))
const open = ref(false)
const cur = computed(() => links.value.find((x) => x.to === route.path)?.label || t('Car progress', '車両進捗'))
watch(() => route.path, () => { open.value = false })
</script>

<style scoped>
.jpnav { position: relative; display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px; margin-bottom: 14px; }
.jpseg { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow-x: auto; max-width: 100%; scrollbar-width: none; }
.jpseg::-webkit-scrollbar { display: none; }
.jpseg a { background: var(--s2); padding: 7px 12px; color: inherit; text-decoration: none; white-space: nowrap; flex: none; }
.jpseg a + a { border-left: 1px solid var(--line); }
.jpseg a.on { background: var(--ac); color: var(--onac, #1a0b05); font-weight: 700; }
.mrow, .mpanel { display: none; }
@media (max-width: 760px) {
  .desk { display: none; }
  .mrow { display: flex; width: 100%; align-items: center; justify-content: space-between; gap: 10px; }
  .mt { font-size: 22px; letter-spacing: -.3px; min-width: 0; }
  .burger { flex: none; width: 42px; height: 42px; display: inline-flex; align-items: center; justify-content: center; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; color: inherit; cursor: pointer; }
  .burger svg { width: 22px; height: 22px; }
  .burger[aria-expanded='true'] { background: var(--ac); color: var(--onac, #1a0b05); }
  .mpanel { display: flex; flex-direction: column; position: absolute; z-index: 15; left: 0; right: 0; top: 52px; background: var(--s2); border: 1px solid var(--line); border-radius: 14px; padding: 6px; box-shadow: 0 12px 30px rgba(0, 0, 0, .45); }
  .mpanel a { padding: 12px 12px; border-radius: 9px; color: inherit; text-decoration: none; }
  .mpanel a.on { background: var(--ac); color: var(--onac, #1a0b05); font-weight: 700; }
  .mlang { padding: 8px 6px 4px; border-top: 1px solid var(--line); margin-top: 4px; }
}
</style>
