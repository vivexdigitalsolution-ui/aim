<template>
  <div class="busy" aria-live="polite" role="status">
    <Transition name="bz">
      <div v-if="show" class="busy-bar" aria-hidden="true"><i /></div>
    </Transition>
    <Transition name="bp">
      <div v-if="show && waited >= 6" class="busy-pill" :class="{ long: waited >= 12 }">
        <span class="spin lg" aria-hidden="true"></span>
        <span class="txt">
          <b>{{ waited >= 12 ? 'Still working ...' : 'Loading ...' }}</b>
          <small>{{ waited >= 12 ? 'This is taking longer than usual. Please wait a little more.' : 'One moment, the page is getting its data.' }}</small>
        </span>
        <small v-if="waited >= 12 && slow" class="sl">Waiting for: {{ slow }}</small>
        <button v-if="waited >= 25" type="button" class="rl" @click="reload">Reload the page</button>
      </div>
    </Transition>
  </div>
</template>

<script setup lang="ts">
// Every request to the database (and every page change) counts. Under half a second nothing shows, so quick screens stay calm;
// after that a bar runs along the top, after 6 s a small box (it never dims or blocks the page) says the page is loading, and when it drags on the box says so and offers a reload.
const count = useBusy()
const router = useRouter()
const show = ref(false), waited = ref(0)
let nav = 0
const busy = computed(() => count.value + nav > 0)
let showT: ReturnType<typeof setTimeout> | null = null, hideT: ReturnType<typeof setTimeout> | null = null, tick: ReturnType<typeof setInterval> | null = null, t0 = 0
const navN = ref(0)
if (import.meta.client) {
  router.beforeEach(() => { nav = 1; navN.value++ })
  router.afterEach(() => { nav = 0; navN.value++ })
  router.onError(() => { nav = 0; navN.value++ })
}
watch([() => count.value, navN], () => {
  if (busy.value) {
    if (hideT) { clearTimeout(hideT); hideT = null }
    if (!showT && !show.value) showT = setTimeout(() => { showT = null; if (busy.value) { show.value = true; t0 = Date.now(); waited.value = 0; tick = setInterval(() => { waited.value = Math.floor((Date.now() - t0) / 1000); const o = busyPending().slice().sort((a, b) => a.t0 - b.t0)[0]; slow.value = o ? o.u + ' (' + Math.round((Date.now() - o.t0) / 1000) + ' s)' : '' }, 500) } }, 500)
  } else {
    if (showT) { clearTimeout(showT); showT = null }
    if (show.value && !hideT) hideT = setTimeout(() => { hideT = null; if (!busy.value) { show.value = false; waited.value = 0; if (tick) { clearInterval(tick); tick = null } } }, 250)
  }
})
const slow = ref('')
const reload = () => location.reload()
onBeforeUnmount(() => { for (const t of [showT, hideT]) if (t) clearTimeout(t); if (tick) clearInterval(tick) })
</script>

<style scoped>
.busy-bar { position: fixed; left: 0; right: 0; top: 0; height: 3px; z-index: 5000; overflow: hidden; background: color-mix(in srgb, var(--ac, #ff6a3d) 22%, transparent); pointer-events: none; }
.busy-bar i { position: absolute; top: 0; bottom: 0; width: 38%; background: var(--ac, #ff6a3d); border-radius: 3px; box-shadow: 0 0 10px var(--ac, #ff6a3d); animation: busyslide 1.15s ease-in-out infinite; }
@keyframes busyslide { 0% { left: -40%; } 100% { left: 102%; } }
.busy-pill { position: fixed; z-index: 4999; left: 50%; top: 42%; transform: translate(-50%, -50%); display: flex; align-items: center; gap: 2px; max-width: min(440px, calc(100vw - 24px)); padding: 12px 18px; border-radius: 16px; border: 1px solid var(--ac, #ff6a3d); background: color-mix(in srgb, var(--s1, #15161b) 92%, transparent); -webkit-backdrop-filter: blur(10px); backdrop-filter: blur(10px); box-shadow: 0 10px 34px rgba(0, 0, 0, .5); color: var(--tx, #fff); pointer-events: none; flex-wrap: wrap; }
.busy-pill .txt { display: flex; flex-direction: column; min-width: 0; }
.busy-pill b { font-size: 14px; } .busy-pill small { color: var(--mu, #aaa); font-size: 12.5px; line-height: 1.35; }
.busy-pill .sl { flex-basis: 100%; margin-top: 6px; font-size: 11px; word-break: break-all; opacity: .8; }
.busy-pill .rl { pointer-events: auto; margin: 8px 0 0 34px; height: 36px; padding: 0 14px; border-radius: 10px; border: 1px solid var(--ac, #ff6a3d); background: var(--ac, #ff6a3d); color: var(--onac, #1a0b05); font-weight: 700; cursor: pointer; }
@media (max-width: 800px) { .busy-pill { top: 40%; } }
.bz-enter-active, .bz-leave-active { transition: opacity .25s; } .bz-enter-from, .bz-leave-to { opacity: 0; }
.bp-enter-active, .bp-leave-active { transition: opacity .3s, transform .3s; } .bp-enter-from, .bp-leave-to { opacity: 0; transform: translate(-50%, calc(-50% + 12px)); }
@media (prefers-reduced-motion: reduce) { .busy-bar i { animation-duration: 3s; } .bp-enter-active, .bp-leave-active { transition: opacity .2s; } }
</style>
