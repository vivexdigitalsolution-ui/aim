<template>
  <!-- the distributor's (or marketing person's) own screens: opened from "My", not part of what a customer is shown -->
  <nav class="mytabs" aria-label="My">
    <NuxtLink v-for="t in tabs" :key="t.to" :to="t.to" class="mytab" :class="{ on: route.path === t.to }">{{ t.label }}</NuxtLink>
  </nav>
</template>

<script setup lang="ts">
const route = useRoute()
const { profile } = useAuth()
const { openPath } = useAimAccess()
const tabs = computed(() => {
  const dist = profile.value?.role === 'distributor'
  return [{ to: '/my', label: 'Invite links' }, ...(dist ? [{ to: '/network', label: 'My network' }] : []), { to: '/earnings', label: 'Earnings' }, ...(dist ? [{ to: '/team', label: 'My team' }] : []), { to: '/account', label: 'Account' }].filter((t) => openPath(t.to))
})
</script>

<style scoped>
.mytabs { display: flex; gap: 6px; flex-wrap: wrap; margin-bottom: 16px; padding-bottom: 10px; border-bottom: 1px solid var(--line); }
.mytab { padding: 8px 14px; border-radius: 20px; border: 1px solid var(--line); color: var(--mu); text-decoration: none; font-size: 13.5px; }
.mytab.on { background: var(--ac); border-color: var(--ac); color: #1a0b05; font-weight: 700; }
</style>
