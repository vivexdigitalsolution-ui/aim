<template>
  <a :href="href" target="_blank" rel="noopener" class="wab" :class="{ sm }" @click.stop>
    <svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M12.04 2a9.9 9.9 0 0 0-8.5 14.95L2 22l5.2-1.5A9.9 9.9 0 1 0 12.04 2zm0 1.8a8.1 8.1 0 1 1-4.3 15l-.3-.18-3 .87.9-2.93-.2-.31A8.1 8.1 0 0 1 12.04 3.8zM8.6 7.4c-.2 0-.5.07-.75.35-.25.27-1 1-1 2.4s1.03 2.8 1.17 3c.15.2 2 3.2 4.95 4.35 2.45.97 2.95.78 3.48.73.53-.05 1.7-.7 1.95-1.37.24-.68.24-1.26.17-1.38-.07-.12-.27-.2-.57-.35-.3-.15-1.7-.84-1.97-.93-.27-.1-.47-.15-.67.15-.2.3-.77.93-.94 1.12-.17.2-.35.22-.65.07-.3-.15-1.26-.46-2.4-1.48-.89-.8-1.48-1.77-1.66-2.07-.17-.3-.02-.46.13-.6.13-.14.3-.35.45-.52.15-.18.2-.3.3-.5.1-.2.05-.37-.03-.52-.07-.15-.65-1.6-.9-2.2-.24-.57-.48-.5-.67-.5z" /></svg>
    <slot />
  </a>
</template>

<script setup lang="ts">
// The green WhatsApp button used on every link we share. `href` is the whole wa.me address.
defineProps<{ href: string; sm?: boolean }>()
</script>

<style scoped>
.wab { display: inline-flex; align-items: center; justify-content: center; gap: 8px; box-sizing: border-box; height: 44px; padding: 0 18px; border-radius: 11px; background: #25d366; color: #06240f; font-weight: 800; font-size: 14.5px; text-decoration: none; line-height: 1; white-space: nowrap; border: 1px solid #25d366; }
.wab:hover, .wab:focus-visible { background: #3ae077; border-color: #3ae077; }
.wab svg { flex: none; }
.wab.sm { height: 40px; font-size: 13.5px; padding: 0 14px; }
</style>
