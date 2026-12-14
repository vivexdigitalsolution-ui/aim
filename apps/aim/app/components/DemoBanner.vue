<template>
  <div class="demobar" role="status">
    <span><b>Demo mode.</b> Bids and lists stay on this device. Nothing is sent.</span>
    <button type="button" class="btn ghost sm" @click="clear">Clear demo</button>
  </div>
</template>

<script setup lang="ts">
const { user } = useAuth()
async function clear() {
  if (!user.value || !(await askYes('Remove every practice bid, buy, watched car and list on this device?', { title: 'Clear demo', ok: 'Clear', cancel: 'Keep' }))) return
  clearDemo(user.value.id)
  location.reload()      // every screen reads the practice items again
}
</script>

<style scoped>
.demobar { display: flex; flex-wrap: wrap; gap: 8px 14px; align-items: center; justify-content: space-between; margin-bottom: 14px; padding: 8px 14px; border-radius: 12px; background: var(--warnbg); border: 1px solid var(--warn); color: var(--warn); font-size: 13px; }
.demobar span { flex: 1 1 220px; min-width: 0; }
</style>
