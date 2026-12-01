<template>
  <AuthShell kind="device">
    <DeviceCheck class="aimdevice" />
  </AuthShell>
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
</script>

<style scoped>
/* inside the AIM sign-in layout the card needs no box of its own */
.aimdevice.card { background: none; border: 0; padding: 0; margin: 0; max-width: none; }
.aimdevice :deep(.btn) { min-height: 48px; }
.aimdevice :deep(label) { color: #b9b9c4; font-size: 13px; }
.aimdevice :deep(input) { min-height: 52px; }
</style>
