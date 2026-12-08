<template>
  <div class="pc" role="group" aria-label="Car photos">
    <div class="stage" :class="{ sheet: cur?.sheet }" @pointerdown="down" @pointerup="up" @pointercancel="start = null">
      <img v-if="cur" :key="cur.url" :src="cur.url" :alt="cur.sheet ? 'Auction sheet' : 'Car photo ' + (i + 1)" draggable="false" loading="lazy" @click="openFull" />
      <span v-else class="muted small">no photo</span>
      <span v-if="cur?.sheet" class="tag">Auction sheet</span>
      <template v-if="list.length > 1">
        <button type="button" class="nav l" aria-label="Previous photo" @click.stop="step(-1)"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 5l-7 7 7 7" /></svg></button>
        <button type="button" class="nav r" aria-label="Next photo" @click.stop="step(1)"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 5l7 7-7 7" /></svg></button>
        <span class="cnt">{{ i + 1 }} / {{ list.length }}</span>
      </template>
      <button v-if="cur" type="button" class="big" aria-label="Open full screen" title="Full screen" @click.stop="openFull">⤢</button>
    </div>
    <div v-if="list.length > 1" ref="strip" class="strip">
      <button v-for="(s, n) in list" :key="s.url" type="button" class="th" :class="{ on: n === i, sh: s.sheet }" :aria-label="s.sheet ? 'Auction sheet' : 'Photo ' + (n + 1)" @click="i = n">
        <img :src="s.url" alt="" loading="lazy" draggable="false" />
        <span v-if="s.sheet" class="shl">Sheet</span>
      </button>
    </div>

    <Teleport to="body">
      <div v-if="full" class="fs" role="dialog" aria-modal="true" aria-label="Photo, full screen" tabindex="-1" ref="fsEl" @click.self="close" @keydown="key" @pointerdown="down" @pointerup="up">
        <div class="fshead">
          <span class="fscnt">{{ i + 1 }} / {{ slides.length }}<template v-if="cur?.sheet"> · Auction sheet</template></span>
          <span class="fsacts">
            <button v-if="cur?.sheet" type="button" class="fsbtn" @click="zoom = !zoom">{{ zoom ? 'Fit to screen' : 'Zoom in' }}</button>
            <a :href="cur?.url" target="_blank" rel="noopener" class="fsbtn"><span class="long">Open original</span><span class="short">Original</span></a>
            <button type="button" class="fsbtn x" aria-label="Close" @click="close">✕</button>
          </span>
        </div>
        <div class="fsbody" :class="{ zoom }" @click.self="close">
          <img v-if="cur" :key="cur.url" :src="cur.url" :alt="cur.sheet ? 'Auction sheet' : 'Car photo'" draggable="false" @click="cur.sheet ? (zoom = !zoom) : close()" />
        </div>
        <template v-if="slides.length > 1">
          <button type="button" class="fsnav l" aria-label="Previous photo" @click.stop="step(-1)"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 5l-7 7 7 7" /></svg></button>
          <button type="button" class="fsnav r" aria-label="Next photo" @click.stop="step(1)"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 5l7 7-7 7" /></svg></button>
        </template>
      </div>
    </Teleport>
  </div>
</template>

<script setup lang="ts">
/** The photos of a car as a carousel, the auction sheet as the last picture. Tap or click a picture for full screen; arrows, swipe and the keyboard (← → Esc) move around. */
const props = withDefaults(defineProps<{ photos?: string[] | null; sheet?: string | null; sheetInline?: boolean }>(), { photos: null, sheet: null, sheetInline: true })
const i = ref(0), full = ref(false), zoom = ref(false)
const fsEl = ref<HTMLElement | null>(null), strip = ref<HTMLElement | null>(null)
const slides = computed(() => [...(props.photos || []).filter(Boolean).map((url) => ({ url, sheet: false })), ...(props.sheet ? [{ url: props.sheet, sheet: true }] : [])])
// sheetInline = false: the sheet is left out of the small gallery (the page shows it itself) but is still in the full-screen viewer
const list = computed(() => (props.sheetInline === false ? slides.value.filter((x) => !x.sheet) : slides.value))
const cur = computed(() => slides.value[i.value])
watch(slides, (s) => { if (i.value >= s.length) i.value = 0 })
watch(i, async () => { zoom.value = false; await nextTick(); strip.value?.querySelector('.th.on')?.scrollIntoView({ block: 'nearest', inline: 'center', behavior: 'smooth' }) })
function step(d: number) { const n = (full.value ? slides.value : list.value).length; if (n) i.value = (i.value + d + n) % n }
async function openFull() { if (!cur.value) return; full.value = true; document.body.style.overflow = 'hidden'; await nextTick(); fsEl.value?.focus() }
// lets a page open the full-screen viewer on a given picture (the page's own auction sheet picture uses this)
async function openAt(n: number) { i.value = Math.max(0, Math.min(n, slides.value.length - 1)); await openFull() }
defineExpose({ openAt, slideCount: () => slides.value.length })
function close() { full.value = false; zoom.value = false; if (cur.value?.sheet && props.sheetInline === false) i.value = 0; document.body.style.overflow = '' }
function key(e: KeyboardEvent) { if (e.key === 'Escape') close(); else if (e.key === 'ArrowLeft') step(-1); else if (e.key === 'ArrowRight') step(1) }
// a swipe along the picture
let start: { x: number; y: number } | null = null
function down(e: PointerEvent) { if (e.pointerType === 'mouse') return; start = { x: e.clientX, y: e.clientY } }
function up(e: PointerEvent) { if (!start) return; const dx = e.clientX - start.x, dy = e.clientY - start.y; start = null; if (Math.abs(dx) > 45 && Math.abs(dx) > Math.abs(dy) * 1.5 && !zoom.value) step(dx < 0 ? 1 : -1) }
onBeforeUnmount(() => { if (full.value) document.body.style.overflow = '' })
</script>

<style scoped>
.pc { display: grid; gap: 8px; min-width: 0; }
.stage { position: relative; aspect-ratio: 4 / 3; background: var(--s2); border-radius: 12px; overflow: hidden; display: grid; place-items: center; touch-action: pan-y; }
.stage img { width: 100%; height: 100%; object-fit: cover; cursor: zoom-in; user-select: none; }
.stage.sheet img { object-fit: contain; background: #fff; }
.tag { position: absolute; left: 10px; top: 10px; background: rgba(0, 0, 0, .65); color: #fff; font-size: 12px; padding: 4px 9px; border-radius: 999px; pointer-events: none; }
.nav, .big { position: absolute; border: 0; cursor: pointer; background: rgba(0, 0, 0, .55); color: #fff; width: 36px; height: 36px; border-radius: 50%; font-size: 22px; line-height: 1; display: grid; place-items: center; padding: 0; transition: background .15s; }
.nav:hover, .big:hover { background: rgba(0, 0, 0, .8); }
.nav svg, .fsnav svg { display: block; }
.nav { top: 50%; transform: translateY(-50%); } .nav.l { left: 8px; } .nav.r { right: 8px; }
.big { right: 8px; top: 8px; font-size: 16px; }
.cnt { position: absolute; right: 10px; bottom: 10px; background: rgba(0, 0, 0, .65); color: #fff; font-size: 12px; padding: 3px 9px; border-radius: 999px; pointer-events: none; }
.strip { display: flex; gap: 6px; overflow-x: auto; padding-bottom: 2px; scrollbar-width: thin; }
.th { position: relative; flex: none; width: 58px; height: 44px; padding: 0; border: 2px solid transparent; border-radius: 8px; overflow: hidden; background: var(--s2); cursor: pointer; opacity: .6; transition: opacity .15s, border-color .15s; }
.th:hover { opacity: .9; } .th.on { opacity: 1; border-color: var(--ac); }
.th img { width: 100%; height: 100%; object-fit: cover; display: block; }
.th.sh img { object-fit: contain; background: #fff; }
.shl { position: absolute; left: 0; right: 0; bottom: 0; background: rgba(0, 0, 0, .7); color: #fff; font-size: 10px; text-align: center; line-height: 14px; }

.fs { position: fixed; inset: 0; z-index: 2000; background: rgba(0, 0, 0, .97); display: flex; flex-direction: column; outline: none; }
.fshead { display: flex; justify-content: space-between; align-items: center; gap: 10px; padding: 10px 14px; color: #fff; flex: none; }
.fscnt { font-size: 14px; opacity: .85; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.fsacts { display: flex; gap: 8px; align-items: center; }
.fsbtn { background: rgba(255, 255, 255, .14); color: #fff; border: 0; border-radius: 10px; height: 38px; padding: 0 14px; font-size: 13px; cursor: pointer; display: inline-flex; align-items: center; text-decoration: none; white-space: nowrap; flex: none; }
.fsbtn .short { display: none; }
.fsbtn:hover { background: rgba(255, 255, 255, .26); } .fsbtn.x { width: 38px; padding: 0; justify-content: center; font-size: 16px; }
.fsbody { flex: 1; min-height: 0; display: grid; place-items: center; padding: 0 56px 18px; overflow: hidden; }
.fsbody img { max-width: 100%; max-height: 100%; object-fit: contain; cursor: zoom-out; user-select: none; }
.fsbody.zoom { overflow: auto; place-items: start center; padding: 0 0 18px; }
.fsbody.zoom img { max-width: none; max-height: none; width: 190%; cursor: zoom-out; }
.fsnav { position: absolute; top: 50%; transform: translateY(-50%); width: 46px; height: 46px; border-radius: 50%; border: 0; background: rgba(255, 255, 255, .16); color: #fff; font-size: 30px; line-height: 1; cursor: pointer; display: grid; place-items: center; padding: 0; }
.fsnav:hover { background: rgba(255, 255, 255, .3); } .fsnav.l { left: 10px; } .fsnav.r { right: 10px; }
@media (max-width: 600px) { .fsbtn { padding: 0 11px; } .fsbtn .long { display: none; } .fsbtn .short { display: inline; } .fsbody { padding: 0 0 14px; } .fsnav { width: 40px; height: 40px; background: rgba(0, 0, 0, .5); } .fsnav.l { left: 6px; } .fsnav.r { right: 6px; } .fsbtn { height: 40px; } }
</style>
