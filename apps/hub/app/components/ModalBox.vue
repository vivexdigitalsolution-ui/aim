<template>
  <div class="mbover" @click.self="$emit('close')" @keydown.esc.stop="$emit('close')">
    <div ref="box" class="mbbox" role="dialog" aria-modal="true" :aria-label="label" tabindex="-1">
      <div class="mbhead"><h2>{{ title }}</h2><button type="button" class="mbx" aria-label="Close" @click="$emit('close')">×</button></div>
      <slot />
    </div>
  </div>
</template>

<script setup lang="ts">
// A pop-up window in the app's look: opens on top, closes with Esc, the X or a click outside. Confirmations (askYes) open above it.
defineProps<{ title: string; label: string }>()
defineEmits<{ close: [] }>()
const box = ref<HTMLElement | null>(null)
let back: HTMLElement | null = null
onMounted(async () => {
  back = document.activeElement as HTMLElement | null
  document.body.style.overflow = 'hidden'
  await nextTick()
  const first = box.value?.querySelector<HTMLElement>('input, select, textarea') || box.value
  first?.focus()
})
onBeforeUnmount(() => { document.body.style.overflow = ''; back?.focus?.() })
</script>

<style scoped>
.mbover { position: fixed; inset: 0; z-index: 100; display: grid; place-items: center; padding: 16px; background: rgba(0, 0, 0, .6); overflow: auto; }
.mbbox { width: 100%; max-width: 560px; max-height: calc(100vh - 32px); overflow-y: auto; background: var(--s1); color: var(--tx); border: 1px solid var(--line); border-radius: 18px; padding: 20px; box-shadow: 0 20px 60px rgba(0, 0, 0, .35); outline: none; }
.mbhead { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; margin-bottom: 14px; }
.mbhead h2 { margin: 0; font-size: 19px; overflow-wrap: anywhere; }
.mbx { flex: none; width: 36px; height: 36px; border-radius: 10px; border: 1px solid var(--line); background: none; color: var(--mu); font-size: 22px; line-height: 1; cursor: pointer; }
.mbx:hover { color: var(--tx); border-color: var(--ac); }
@media (max-width: 560px) { .mbover { align-items: end; padding: 0; } .mbbox { max-width: none; max-height: 92vh; border-radius: 18px 18px 0 0; padding: 16px 16px calc(20px + env(safe-area-inset-bottom)); } }
</style>
