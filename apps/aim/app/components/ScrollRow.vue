<template>
  <div class="srow">
    <button v-show="canL" type="button" class="arr l" :aria-label="'Scroll left'" @click="go(-1)">‹</button>
    <div ref="box" class="sbox" @scroll.passive="check"><slot /></div>
    <button v-show="canR" type="button" class="arr r" :aria-label="'Scroll right'" @click="go(1)">›</button>
  </div>
</template>

<script setup lang="ts">
// A row that scrolls sideways: arrow buttons with a mouse, swiping with a finger. No scroll bar.
const box = ref<HTMLElement>(), canL = ref(false), canR = ref(false)
function check() { const b = box.value; if (!b) return; canL.value = b.scrollLeft > 2; canR.value = b.scrollLeft + b.clientWidth < b.scrollWidth - 2 }
function go(d: number) { const b = box.value; if (b) b.scrollBy({ left: d * Math.max(160, b.clientWidth * 0.6), behavior: 'smooth' }) }
let ro: ResizeObserver | undefined
onMounted(() => { check(); ro = new ResizeObserver(check); if (box.value) { ro.observe(box.value); if (box.value.firstElementChild) ro.observe(box.value.firstElementChild) } })
onBeforeUnmount(() => ro?.disconnect())
defineExpose({ box })
</script>

<style scoped>
.srow { position: relative; }
.sbox { overflow-x: auto; scrollbar-width: none; -ms-overflow-style: none; -webkit-overflow-scrolling: touch; touch-action: pan-x pan-y; position: relative; }
.sbox::-webkit-scrollbar { display: none; }
.arr { position: absolute; top: 50%; transform: translateY(-50%); z-index: 3; width: 28px; height: 28px; border-radius: 50%; border: 1px solid var(--line); background: var(--s2); color: var(--tx); font-size: 18px; line-height: 1; cursor: pointer; display: grid; place-items: center; padding: 0 0 2px; transition: all .18s; box-shadow: 0 2px 8px rgba(0, 0, 0, .4); }
.arr:hover { background: var(--ac); border-color: var(--ac); color: #fff; }
.arr.l { left: 2px; } .arr.r { right: 2px; }
@media (pointer: coarse) { .arr { display: none; } }
</style>
