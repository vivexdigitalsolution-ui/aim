<template>
  <nav class="jpnav" :aria-label="t('Japan screens', '日本業務メニュー')">
    <div class="row wrap" style="gap: 6px; justify-content: flex-start">
      <NuxtLink v-for="x in links" :key="x.to" :to="x.to" class="chip tag" :class="{ on: route.path === x.to }">{{ x.label }}</NuxtLink>
    </div>
    <JpLang />
  </nav>
</template>

<script setup lang="ts">
const route = useRoute()
const { t } = useJp()
const { isAdmin } = useAuth()
const { canPath } = useAccess()
const allLinks = computed(() => [{ to: '/japan', label: t('Car files', '車両ファイル') }, { to: '/japan/cash', label: t('Cash flow', '資金繰り') }, { to: '/japan/refunds', label: t('Refunds', '還付管理') }, { to: '/japan/estimate', label: t('Export estimate', '輸出費用見積') }, { to: '/japan/lists', label: t('Lists', 'リスト') }, { to: '/japan/rates', label: t('Rates', '料金表') },
  ...(isAdmin.value ? [{ to: '/japan/boss', label: t('Boss view', '経営ビュー') }, { to: '/japan/commission', label: t('Commission setup', 'コミッション設定') }] : [])])
const links = computed(() => allLinks.value.filter((x) => canPath(x.to)))
</script>

<style scoped>
.jpnav { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px; margin-bottom: 14px; }
</style>
