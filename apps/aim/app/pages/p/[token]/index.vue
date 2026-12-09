<template>
  <div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list" class="card">
      <h2>This link is not valid any more</h2>
      <p class="muted" style="margin: 6px 0 0">It may have been replaced. Please ask us for the new link.</p>
    </div>

    <LinkEnded v-else-if="list.expired" :whatsapp="list.whatsapp" />

    <template v-else>
      <div class="hd">
        <h1>Japan auction cars for you</h1>
        <button type="button" class="btn ghost sm about" @click="welcome = true">About PAW-J</button>
      </div>
      <p class="sub" style="white-space: pre-line">{{ list.intro || 'Cars from the Japan auctions that we picked for AP holders. Open a car to see the photos and the import price. Tell us which one you like and we will look after you.' }}</p>
      <div v-if="list.items.length && waDigits" class="more top">
        <div><b>Want more models, or the full list?</b><span class="muted small">This page shows only a small part of what is at the Japan auctions today. We can send you every model and grade with import prices. Tell us what you are looking for.</span></div>
        <WaButton :href="moreWa" class="morebtn">WhatsApp: send me more models</WaButton>
      </div>
      <div v-if="!list.items.length" class="card muted">{{ list.published_at ? 'Every car on this list has closed. Please ask us for the newest list.' : 'This list is not ready yet. Please ask us to send the link again in a moment.' }}</div>

      <div class="grid pl">
        <div v-for="c in list.items" :key="c.lot_id" class="card car">
          <NuxtLink :to="carTo(c)" class="lk">
            <div class="ph shield"><img v-if="c.photo" :src="c.photo" loading="lazy" alt="" /><span v-else class="muted small">no photo</span><span class="kb" :class="{ op: c.kind === 'one_price' }">{{ c.kind === 'one_price' ? 'One price' : 'Bidding' }}</span></div>
            <div class="bd">
              <b>{{ c.title }}</b>
              <div class="muted small">{{ [c.year, c.km != null ? c.km.toLocaleString('en-US') + ' km' : null, c.grade ? 'Grade ' + grade(c.grade) : null].filter(Boolean).join(' · ') }}</div>
              <div class="muted small">{{ c.venue }}<template v-if="c.closes_at"> · {{ c.kind === 'one_price' ? 'offer ends in' : 'closes in' }} {{ left(c.closes_at) }}</template></div>
              <div class="imp"><span>Import price</span><b>RM {{ n(c.import_myr) }}</b></div>
            </div>
          </NuxtLink>
          <div class="act">
            <WaButton v-if="waDigits" :href="waFor(c)" sm>WhatsApp: I want this car</WaButton>
            <NuxtLink :to="carTo(c)" class="btn ghost sm det">Details</NuxtLink>
          </div>
        </div>
      </div>
      <div v-if="list.items.length && waDigits" class="more end">
        <div><b>Want more models, or the full list?</b><span class="muted small">This page shows only a small part of what is at the Japan auctions today. We can send you every model and grade with import prices. Tell us what you are looking for.</span></div>
        <WaButton :href="moreWa" class="morebtn">WhatsApp: send me more models</WaButton>
      </div>
      <p class="muted small" style="margin-top: 16px">Import price = the car, agent fee and shipping, duty, port clearance, inland transfer and AP fee, at the prices when this list was made{{ list.published_at ? ' (' + fmtMytDateTime(list.published_at) + ' MYT)' : '' }}. The final auction price can be higher or lower. Add your own margin.</p>
    </template>

    <Transition name="wz">
      <div v-if="welcome" class="wov" @click.self="welcome = false" @keydown.esc="welcome = false">
        <div class="wbox" role="dialog" aria-modal="true" aria-labelledby="wt" tabindex="-1" ref="box">
          <button type="button" class="wx" aria-label="Close" title="Close" @click="welcome = false"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18" /></svg></button>
          <div class="wlogo">PAW-J</div>
          <small class="wsmall">PUBLIC AUTO WORLD JAPAN CO., LTD.</small>
          <h2 id="wt">Your direct gateway to Japanese car auctions</h2>
          <p>PAW-J is a vehicle exporter. We connect Malaysian dealers to thousands of quality cars at the major Japanese auctions, with every price shown in Ringgit.</p>
          <div v-if="vidOk" class="wvid" :class="{ paused }">
            <video ref="vid" src="/promo/aim-tour.webm" poster="/promo/aim-tour.jpg" muted loop playsinline :autoplay="!reduceMotion" preload="metadata" aria-label="A short tour of the AIM app with example cars from the Japan auctions" @error="vidOk = false" @play="paused = false" @pause="paused = true" @click="togglePlay"></video>
            <button type="button" class="wplay" :aria-label="paused ? 'Play the video' : 'Pause the video'" @click="togglePlay"><svg v-if="paused" viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M8 5.5v13a1 1 0 0 0 1.5.86l10.5-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z" /></svg><svg v-else viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><rect x="6" y="5" width="4" height="14" rx="1" /><rect x="14" y="5" width="4" height="14" rx="1" /></svg></button>
            <button type="button" class="wfull" aria-label="Full screen" title="Full screen" @click="fullVideo"><svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" /></svg></button>
            <span class="wvcap">See AIM in action · example cars, sold prices hidden</span>
          </div>
          <div class="wwhy">
            <b>Why we are sharing this list</b>
            <p>These are cars from the Japan auctions that we picked for AP holders: some are bid for at the auction, some are One price cars sold at a fixed price to the first buyer. Each shows its import price: the car, agent fee and shipping, duty, port, inland transfer and AP fee. Open any car, then tell us if you want to ask a question, bid or buy. We will contact you, invite you to register, and agree the terms of payment and the CIF price for each car before we bid or buy for you.</p>
          </div>
          <div class="wjoin">
            <b>Join the AIM members</b>
            <p>Members see every open auction car with its import cost in RM, and place their bid orders themselves.</p>
            <div class="wacts">
              <a :href="joinUrl('/register')" class="btn jn">Join us</a>
              <a :href="joinUrl('/login')" class="btn ghost jn">I am a member: sign in</a>
            </div>
          </div>
          <a href="https://www.paw-j.com" target="_blank" rel="noopener" class="wsite">Know more about us at www.paw-j.com</a>
          <button type="button" class="btn ghost wview" @click="welcome = false">View the recommended cars</button>
        </div>
      </div>
    </Transition>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime, timeLeft } from '@aim/core'

definePageMeta({ layout: 'public' })
const db = useDb()
const route = useRoute()
const now = useNow()
const token = route.params.token as string
const refCode = (route.query.ref as string) || ''
// the short tour of the app in the welcome box: plays by itself without sound (not when the phone asks for less motion), tap to pause
const vid = ref<HTMLVideoElement | null>(null), vidOk = ref(true), paused = ref(true)
const reduceMotion = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches
function fullVideo() { const v: any = vid.value; if (!v) return; (v.requestFullscreen || v.webkitRequestFullscreen || v.webkitEnterFullscreen)?.call(v); v.play?.().catch(() => {}) }
function togglePlay() { const v = vid.value; if (!v) return; if (v.paused) v.play().catch(() => {}); else v.pause() }
// Register and sign-in belong to the AIM site. The staff hub does not have them, so always go to the AIM address (your own AIM app when testing on this PC).
function joinUrl(path: string) {
  const local = ['localhost', '127.0.0.1'].includes(location.hostname)
  const base = local ? `${location.protocol}//${location.hostname}:3040` : outsiderUrl()
  return base + path + (refCode && path === '/register' ? `?ref=${encodeURIComponent(refCode)}` : '')
}
const welcome = ref(false), box = ref<HTMLElement | null>(null)
const list = ref<any>(null)
const loading = ref(true)
const grade = (g: string) => String(g).trim().replace(/^(\d+(?:\.\d+)?)[A-Z]$/, '$1')      // 4.5B is shown as 4.5
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
const carTo = (c: any) => ({ path: `/p/${token}/${c.lot_id}`, query: refCode ? { ref: refCode } : {} })
// the WhatsApp button: opens a chat to our number with the car and its page link already written, so we know which car they mean
const waDigits = computed(() => String(list.value?.whatsapp || '').replace(/[^0-9]/g, ''))
const moreWa = computed(() => `https://wa.me/${waDigits.value}?text=${encodeURIComponent('Hi, I saw your recommended list. I would like to see more models, or the full list. I am looking for: ')}`)
const waFor = (c: any) => `https://wa.me/${waDigits.value}?text=${encodeURIComponent('Hi, I am interested in ' + (c.title || 'this car') + (c.year ? ', ' + c.year : '') + (c.import_myr != null ? '. Import price RM ' + n(c.import_myr) : '') + '.\n' + location.origin + `/p/${token}/${c.lot_id}` + (refCode ? '?ref=' + encodeURIComponent(refCode) : ''))}`
onMounted(async () => {
  try { const { data } = await db.rpc('promo_get', { p_token: token }); list.value = data } catch { list.value = null } finally { loading.value = false }
  // the welcome box opens once for each visit (the About PAW-J button opens it again)
  if (list.value && !sessionStorage.getItem('promo-welcome')) { sessionStorage.setItem('promo-welcome', '1'); setTimeout(() => { welcome.value = true }, 350) }
})
watch(welcome, async (v) => { if (v) { await nextTick(); box.value?.focus() } })
</script>

<style scoped>
.more { display: flex; flex-wrap: wrap; align-items: center; gap: 12px 18px; border: 1px solid var(--ac); border-radius: 14px; padding: 14px 16px; background: color-mix(in srgb, var(--ac) 8%, var(--s1)); margin: 4px 0 16px; }
.more > div { flex: 1 1 280px; display: grid; gap: 4px; min-width: 0; } .more b { font-size: 16px; }
.more.end { margin-top: 18px; }
.more :deep(.morebtn) { flex: 0 1 300px; min-height: 46px; }
@media (max-width: 560px) { .more :deep(.morebtn) { flex: 1 1 100%; } }
.pl { grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); }
.car { padding: 0; overflow: hidden; display: flex; flex-direction: column; color: inherit; }
.lk { display: flex; flex-direction: column; text-decoration: none; color: inherit; flex: 1; }
.act { display: flex; gap: 8px; padding: 0 14px 14px; }
.act :deep(.wab) { flex: 1.6; min-width: 0; padding: 0 8px; font-size: 13px; white-space: normal; text-align: center; line-height: 1.15; }
.det { flex: 1; display: inline-flex; align-items: center; justify-content: center; box-sizing: border-box; height: 40px; text-decoration: none; }
.ph { aspect-ratio: 4 / 3; background: var(--s2); display: grid; place-items: center; overflow: hidden; position: relative; }
.ph img { width: 100%; height: 100%; object-fit: cover; }
.bd { padding: 12px 14px 14px; display: flex; flex-direction: column; gap: 3px; }
.kb { position: absolute; left: 10px; top: 10px; font-size: 11.5px; font-weight: 700; letter-spacing: .3px; padding: 4px 11px; border-radius: 999px; background: rgba(0, 0, 0, .66); color: #fff; }
.kb.op { background: var(--ac); color: var(--onac, #1a0b05); }
.imp { display: flex; justify-content: space-between; align-items: baseline; margin-top: 8px; padding-top: 8px; border-top: 1px solid var(--line); }
.imp span { color: var(--mu); font-size: 13px; } .imp b { font-size: 18px; }
.car:hover .det { border-color: var(--ac); color: var(--ac); }

.hd { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
.hd h1 { margin: 0; }
.about { flex: none; }

/* the welcome box: a glass card that grows from the centre, slowly */
.wov { position: fixed; inset: 0; z-index: 3000; display: grid; place-items: center; padding: 16px; background: rgba(5, 6, 10, .5); -webkit-backdrop-filter: blur(7px); backdrop-filter: blur(7px); }
.wbox { position: relative; width: min(640px, 100%); max-height: calc(100dvh - 32px); overflow-y: auto; padding: 26px 24px 22px; border-radius: 20px; border: 1px solid rgba(255, 255, 255, .16); background: color-mix(in srgb, var(--s1, #15161b) 74%, transparent); -webkit-backdrop-filter: blur(18px) saturate(1.2); backdrop-filter: blur(18px) saturate(1.2); box-shadow: 0 24px 70px rgba(0, 0, 0, .5); outline: none; text-align: left; }
.wbox h2 { margin: 6px 0 8px; font-size: 21px; line-height: 1.25; }
.wbox p { margin: 0 0 10px; color: var(--mu); font-size: 14px; line-height: 1.55; }
.wx { position: absolute; top: 12px; right: 12px; width: 38px; height: 38px; border-radius: 50%; border: 1px solid var(--line); background: rgba(255, 255, 255, .08); color: inherit; display: grid; place-items: center; cursor: pointer; padding: 0; transition: background .15s, border-color .15s; }
.wx:hover { background: rgba(255, 255, 255, .18); border-color: var(--ac); }
.wlogo { display: inline-grid; place-items: center; height: 36px; padding: 0 12px; border-radius: 10px; background: var(--ac); color: var(--onac, #1a0b05); font-weight: 800; letter-spacing: .5px; }
.wsmall { display: block; margin-top: 8px; color: var(--mu); letter-spacing: .6px; font-size: 11px; }
.wwhy, .wjoin { margin-top: 12px; padding: 12px 14px; border-radius: 14px; background: rgba(255, 255, 255, .06); border: 1px solid var(--line); }
.wwhy b, .wjoin b { display: block; margin-bottom: 4px; font-size: 14px; }
.wwhy p, .wjoin p { margin-bottom: 0; }
.wacts { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 12px; }
.wacts .btn { display: inline-flex; align-items: center; justify-content: center; text-decoration: none; height: 40px; box-sizing: border-box; white-space: nowrap; }
.wsite { display: block; margin-top: 14px; text-align: center; color: var(--ac); font-size: 14px; font-weight: 600; text-decoration: none; }
.wsite:hover { text-decoration: underline; }
.wview { width: 100%; height: 42px; margin-top: 12px; box-sizing: border-box; }
.wz-enter-active { transition: opacity .6s ease; } .wz-leave-active { transition: opacity .25s ease; }
.wz-enter-from, .wz-leave-to { opacity: 0; }
.wz-enter-active .wbox { animation: wzin .8s cubic-bezier(.16, .84, .3, 1) both; }
.wz-leave-active .wbox { transition: transform .25s ease; transform: scale(.94); }
@keyframes wzin { from { opacity: 0; transform: scale(.55); } to { opacity: 1; transform: scale(1); } }
@media (prefers-reduced-motion: reduce) { .wz-enter-active .wbox { animation: none; } .wz-enter-active, .wz-leave-active { transition: none; } }
@media (max-width: 480px) { .wbox { padding: 22px 16px 16px; border-radius: 18px; } .wbox h2 { font-size: 19px; } .wacts .btn { flex: 1 1 100%; } }
.jn { display: inline-flex; align-items: center; text-decoration: none; }
.wvid { position: relative; margin: 4px 0 14px; border-radius: 12px; overflow: hidden; background: #0b0b0d; border: 1px solid var(--line); aspect-ratio: 16 / 9; }
.wvid video { width: 100%; height: 100%; object-fit: cover; display: block; cursor: pointer; }
.wplay { position: absolute; right: 10px; bottom: 10px; width: 40px; height: 40px; border-radius: 50%; border: 0; background: rgba(0, 0, 0, .6); color: #fff; display: grid; place-items: center; padding: 0; cursor: pointer; opacity: .85; transition: opacity .2s, background .2s; }
.wplay:hover, .wplay:focus-visible { opacity: 1; background: var(--ac); color: var(--onac, #1a0b05); }
.wvid.paused .wplay { width: 54px; height: 54px; right: 50%; bottom: 50%; transform: translate(50%, 50%); opacity: 1; background: var(--ac); color: var(--onac, #1a0b05); }
.wfull { position: absolute; right: 10px; top: 10px; width: 32px; height: 32px; border-radius: 50%; border: 0; background: rgba(0, 0, 0, .6); color: #fff; display: grid; place-items: center; padding: 0; cursor: pointer; } .wfull:hover, .wfull:focus-visible { background: var(--ac); color: var(--onac, #1a0b05); }
.wvcap { position: absolute; left: 10px; bottom: 10px; background: rgba(0, 0, 0, .62); color: #fff; font-size: 11.5px; font-weight: 600; padding: 4px 10px; border-radius: 999px; pointer-events: none; }
.wvid.paused .wvcap { display: none; }
</style>
