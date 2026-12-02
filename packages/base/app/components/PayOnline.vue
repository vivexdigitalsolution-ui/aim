<template>
  <NuxtLink v-if="online" :to="`/checkout?plan=${plan.id}${period ? '&period=' + period : ''}`" class="btn payon" :class="{ ghost }">{{ label || 'Pay online' }}</NuxtLink>
</template>

<script setup lang="ts">
import type { Plan } from '../composables/useAuth'
defineProps<{ plan: Plan; label?: string; ghost?: boolean; period?: 'month' | 'year' }>()
const { online, load } = useMembership()
onMounted(load)
</script>

<style scoped>
.payon { display: flex; align-items: center; justify-content: center; text-align: center; height: auto; min-height: 40px; padding: 8px 14px; text-decoration: none; }
</style>
