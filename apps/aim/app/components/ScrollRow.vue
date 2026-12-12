<template>
  <div class="srow">
    <button v-show="canL" type="button" class="arr l" :aria-label="'Scroll left'" @click="go(-1)"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m14.500 5-7 7 7 7" /></svg></button>
    <div ref="box" class="sbox" @scroll.passive="check"><slot /></div>
    <button v-show="canR" type="button" class="arr r" :aria-label="'Scroll right'" @click="go(1)"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9.500 5 7 7-7 7" /></svg></button>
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
.arr { position: absolute; top: 50%; transform: translateY(-50%); z-index: 3; width: 30px; height: 30px; border-radius: 50%; border: 0; background: transparent; color: var(--tx); opacity: .55; cursor: pointer; display: grid; place-items: center; padding: 0; transition: background .18s, color .18s, opacity .18s; }
.arr svg { width: 22px; height: 22px; display: block; }
.arr:hover, .arr:focus-visible { background: var(--ac); color: #fff; opacity: 1; outline: none; }
.arr.l { left: 2px; } .arr.r { right: 2px; }
@media (pointer: coarse) { .arr { display: none; } }
</style>
