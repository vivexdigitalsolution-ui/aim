<template>
  <div class="pub" @dragstart.prevent><div class="pubin"><div class="brand" style="padding: 0 0 14px"><div class="logo" :class="{ wj: walkin }">{{ walkin ? 'PAW-J' : 'AIM' }}</div><div><b>{{ walkin ? 'Public Auto World Japan' : 'Auction Import Margin' }}</b><small>Cars picked for you</small></div></div><slot /></div></div>
</template>

<script setup lang="ts">
// the walk-in customer link (/w/) is shown under the PAW-J name: the customer is in our shop, and the word "margin" is not for them
const walkin = computed(() => useRoute().path.startsWith('/w/'))
// A light guard on a shared page: no right-click menu anywhere (the typing boxes keep theirs, to paste), no dragging a picture out, no printing the pictures. It stops casual saving only; it cannot stop someone who knows how.
function guard(e: MouseEvent) { if (!(e.target as HTMLElement)?.closest?.('input, textarea')) e.preventDefault() }
onMounted(() => document.addEventListener('contextmenu', guard))      // the whole page, margins and background too
onBeforeUnmount(() => document.removeEventListener('contextmenu', guard))
</script>

<style scoped>
.logo.wj { width: auto; padding: 0 9px; }
.pub { min-height: 100%; padding: 18px 14px 60px; }
.pubin { max-width: 720px; margin: 0 auto; }
.pubin :deep(img) { -webkit-user-drag: none; user-select: none; -webkit-touch-callout: none; }
/* a clear sheet over the picture, so a right-click never lands on the picture itself */
.pubin :deep(.shield) { position: relative; }
.pubin :deep(.shield)::after { content: ''; position: absolute; inset: 0; }
@media print { .pubin :deep(img) { display: none !important; } }
</style>
