<template>
  <div class="dp-parts">
    <DealerCompanies :dealer-id="dealerId" />
    <DealerShipTo :dealer-id="dealerId" />
    <div v-if="isHubApp" class="dp-terms"><MoneyTerms :dealer-id="dealerId" /></div>
  </div>
</template>

<script setup lang="ts">
// what belongs to a dealer, with or without a login: AP companies, where the documents go, payment terms (staff app only)
defineProps<{ dealerId: string }>()
const isHubApp = useRuntimeConfig().public.hub === true
</script>

<style scoped>
.dp-parts { display: grid; gap: 14px; }
.dp-terms { border-top: 1px solid var(--line); padding-top: 12px; }
</style>
