<template>
  <div class="card ended">
    <div class="ic" aria-hidden="true"><svg viewBox="0 0 24 24" width="34" height="34" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></svg></div>
    <h2>This link has ended</h2>
    <p>The cars on this page were only shown for a limited time, so the page is no longer open.</p>
    <p>If you are still interested, please contact our sales team. They will gladly share the latest cars and prices with you.</p>
    <WaButton v-if="digits" :href="href">WhatsApp our sales team</WaButton>
    <div v-if="digits" class="muted small num">{{ pretty }}</div>
  </div>
</template>

<script setup lang="ts">
// Shown in place of the list or a car when a shared link has passed its end time (the server sends only `expired` and our number).
const props = defineProps<{ whatsapp?: string | null }>()
const digits = computed(() => String(props.whatsapp || '').replace(/[^0-9]/g, ''))
const pretty = computed(() => (digits.value.length > 8 ? '+' + digits.value : digits.value))
const href = computed(() => `https://wa.me/${digits.value}?text=${encodeURIComponent('Hi, the link you sent me has ended. I would like to see the cars again.')}`)
</script>

<style scoped>
.ended { text-align: center; padding: 34px 22px; margin-top: 18px; display: grid; justify-items: center; gap: 10px; }
.ic { width: 70px; height: 70px; border-radius: 50%; border: 2px solid var(--ac); color: var(--ac); display: grid; place-items: center; }
.ended h2 { margin: 6px 0 0; font-size: 22px; }
.ended p { margin: 0; max-width: 420px; color: var(--mu); line-height: 1.55; }
.ended .wab { margin-top: 12px; width: min(320px, 100%); height: 48px; }
.num { margin-top: 2px; }
</style>
