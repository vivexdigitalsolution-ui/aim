<template>
  <a v-if="link" :href="link" target="_blank" rel="noopener" class="btn askus" :class="{ ghost }">{{ label || 'Ask us on WhatsApp' }}</a>
  <p v-else-if="showNone" class="muted small" style="margin: 0">To change your plan, contact the team.</p>
</template>

<script setup lang="ts">
import type { Plan } from '../composables/useAuth'
const props = defineProps<{ plan: Plan; keep?: boolean; ghost?: boolean; label?: string; showNone?: boolean; period?: 'month' | 'year' }>()
const { whatsappLink } = useMembership()
const link = computed(() => whatsappLink(props.plan, props.keep, props.period))
</script>

<style scoped>
.askus { display: flex; align-items: center; justify-content: center; text-align: center; height: auto; min-height: 40px; padding: 8px 14px; text-decoration: none; }
</style>
