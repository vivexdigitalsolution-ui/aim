<template>
  <div>
    <BackLink :to="`/w/${token}`">All cars</BackLink>
    <div v-if="loading" class="muted" style="margin-top: 14px"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <LinkEnded v-else-if="car?.expired" :whatsapp="car.whatsapp" />
    <div v-else-if="!car" class="card" style="margin-top: 14px">
      <h2>This car is not available any more</h2>
      <p class="muted" style="margin: 6px 0 0">Its auction has closed, or the link has been replaced. Please contact us for the newest cars.</p>
    </div>

    <template v-else>
      <div class="card" style="padding: 10px; margin-top: 10px">
        <div class="hero shield"><img v-if="photos[pi]" :src="photos[pi]" alt="" /><span v-else class="muted">no photo</span></div>
        <div v-if="photos.length > 1" class="thumbs"><button v-for="(p, i) in photos" :key="p" type="button" class="th shield" :class="{ on: i === pi }" :aria-label="'Photo ' + (i + 1)" @click="pi = i"><img :src="p" loading="lazy" alt="" /></button></div>
      </div>

      <div class="card" style="margin-top: 14px">
        <div class="muted small">{{ car.venue }}<template v-if="car.closes_at"> · {{ car.kind === 'one_price' ? 'offer ends in' : 'closes in' }} {{ left(car.closes_at) }}</template></div>
        <span v-if="car.kind === 'one_price'" class="kb">One price</span>
        <h1 style="margin-top: 4px">{{ car.title || car.brand + ' ' + car.model }}</h1>
        <div class="kv"><div v-for="r in specs" :key="r[0]"><small>{{ r[0] }}</small><b>{{ r[1] }}</b></div></div>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>What you pay, ready to register</h2>
        <div class="bkr"><span class="lb">Car price<small>the car and shipping to Malaysia</small></span><b class="vl">RM {{ n(car.car_myr) }}</b></div>
        <div class="bkr"><span class="lb">Import duty &amp; taxes</span><b class="vl">RM {{ n(car.duty_myr) }}</b></div>
        <div class="bkr"><span class="lb">Other fees<small>port, transport and papers</small></span><b class="vl">RM {{ n(car.fees_myr) }}</b></div>
        <div class="bkr sum"><span class="lb"><b>Total import price</b></span><b class="vl tot">RM {{ n(car.total_myr) }}</b></div>
        <div class="muted small" style="margin-top: 8px">A guide at today's rates. The final price is set at the auction.</div>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>Like this car?</h2>
        <p class="muted small" style="margin: 4px 0 12px">Tap WhatsApp: we will see which car you mean and reply to you.</p>
        <WaButton v-if="car.whatsapp" :href="waLink" class="wbig">WhatsApp: I am interested in this car</WaButton>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { timeLeft } from '@aim/core'

definePageMeta({ layout: 'public' })
const db = useDb()
const route = useRoute()
const now = useNow()
const token = route.params.token as string
const lot = route.params.id as string
const car = ref<any>(null), loading = ref(true), pi = ref(0)
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
const photos = computed<string[]>(() => (Array.isArray(car.value?.photos) ? car.value.photos : []))
const gradeParts = computed(() => { const g = String(car.value?.grade || '').trim(), m = g.match(/^(\d+(?:\.\d+)?)([A-Z])$/); return { auction: m ? m[1]! : g || null, interior: car.value?.interior_grade || (m ? m[2]! : null) } })
const specs = computed(() => {
  const c = car.value || {}
  return ([['Year', c.year], ['Mileage', c.km != null ? Number(c.km).toLocaleString('en-US') + ' km' : null], ['Auction grade', gradeParts.value.auction], ['Interior', gradeParts.value.interior], ['Engine', c.cc ? Number(c.cc).toLocaleString('en-US') + ' cc' : null], ['Transmission', c.transmission], ['Fuel', c.fuel], ['Drive', c.drive], ['Colour', c.color]] as [string, any][]).filter((r) => r[1] != null && r[1] !== '')
})
const waLink = computed(() => `https://wa.me/${String(car.value.whatsapp).replace(/[^0-9]/g, '')}?text=${encodeURIComponent(`Hi, I am ${car.value.label}. I am interested in ${car.value.title || car.value.brand + ' ' + car.value.model}${car.value.year ? ', ' + car.value.year : ''}. Total import price RM ${n(car.value.total_myr)}.\n${location.origin}${route.path}`)}`)
onMounted(async () => {
  try { const { data } = await db.rpc('walkin_car', { p_token: token, p_lot: lot }); car.value = data } catch { car.value = null } finally { loading.value = false }
})
</script>

<style scoped>
.hero { aspect-ratio: 4 / 3; background: var(--s2); border-radius: 10px; overflow: hidden; display: grid; place-items: center; }
.hero img { width: 100%; height: 100%; object-fit: contain; }
.thumbs { display: flex; gap: 6px; overflow-x: auto; margin-top: 8px; }
.thumbs .th { width: 72px; height: 54px; padding: 0; border-radius: 6px; cursor: pointer; opacity: .65; border: 2px solid transparent; flex: none; overflow: hidden; background: var(--s2); }
.thumbs .th img { width: 100%; height: 100%; object-fit: cover; display: block; }
.thumbs .th.on { opacity: 1; border-color: var(--ac); }
.kv { display: grid; grid-template-columns: repeat(auto-fill, minmax(130px, 1fr)); gap: 8px; margin-top: 12px; }
.kv div { background: var(--s2); border-radius: 10px; padding: 8px 10px; display: flex; flex-direction: column; min-width: 0; }
.kv small { color: var(--mu); font-size: 11px; } .kv b { font-size: 14px; }
.bkr { display: flex; justify-content: space-between; align-items: center; gap: 12px; padding: 10px 0; border-bottom: 1px solid var(--line); }
.bkr .lb { display: grid; gap: 1px; min-width: 0; color: var(--mu); } .bkr .lb small { font-size: 12px; color: var(--mu2); }
.bkr .vl { flex: none; font-variant-numeric: tabular-nums; }
.bkr.sum { border-top: 2px solid var(--line); border-bottom: 0; font-size: 18px; } .bkr.sum .lb { color: inherit; } .tot { color: var(--ac); font-size: 22px; }
.kb { display: inline-block; margin-top: 6px; font-size: 11px; font-weight: 700; padding: 2px 9px; border-radius: 999px; background: var(--ac); color: var(--onac, #1a0b05); }
.card .wbig { width: 100%; height: 50px; font-size: 15px; }
</style>
