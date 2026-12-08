<template>
  <div>
    <div v-if="loading" class="muted">Loading ...</div>
    <div v-else-if="!list" class="card">
      <h2>This link is not valid any more</h2>
      <p class="muted" style="margin: 6px 0 0">It may have been replaced. Please ask us for the new link.</p>
    </div>

    <template v-else>
      <h1>Japan auction cars for you</h1>
      <p class="sub" style="white-space: pre-line">{{ list.intro || 'Cars from the Japan auctions that we picked for AP holders. Open a car to see the photos and the import price. Tell us which one you like and we will look after you.' }}</p>
      <div v-if="!list.items.length" class="card muted">Every car on this list has closed. Please ask us for the newest list.</div>

      <div class="grid pl">
        <NuxtLink v-for="c in list.items" :key="c.lot_id" :to="{ path: `/p/${token}/${c.lot_id}`, query: refCode ? { ref: refCode } : {} }" class="card car">
          <div class="ph"><img v-if="c.photo" :src="c.photo" loading="lazy" alt="" /><span v-else class="muted small">no photo</span></div>
          <div class="bd">
            <b>{{ c.title }}</b>
            <div class="muted small">{{ [c.year, c.km != null ? c.km.toLocaleString('en-US') + ' km' : null, c.grade ? 'Grade ' + c.grade : null].filter(Boolean).join(' · ') }}</div>
            <div class="muted small">{{ c.venue }} · closes in {{ left(c.closes_at) }}</div>
            <div class="imp"><span>Import price</span><b>RM {{ n(c.import_myr) }}</b></div>
            <span class="more">See the car →</span>
          </div>
        </NuxtLink>
      </div>
      <p class="muted small" style="margin-top: 16px">Import price = the car, agent fee and shipping, duty, port clearance, inland transfer and AP fee, at the prices when this list was made{{ list.published_at ? ' (' + fmtMytDateTime(list.published_at) + ' MYT)' : '' }}. The final auction price can be higher or lower. Add your own margin.</p>
    </template>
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
const list = ref<any>(null)
const loading = ref(true)
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
onMounted(async () => {
  try { const { data } = await db.rpc('promo_get', { p_token: token }); list.value = data } catch { list.value = null } finally { loading.value = false }
})
</script>

<style scoped>
.pl { grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); }
.car { padding: 0; overflow: hidden; display: flex; flex-direction: column; text-decoration: none; color: inherit; }
.ph { aspect-ratio: 4 / 3; background: var(--s2); display: grid; place-items: center; overflow: hidden; }
.ph img { width: 100%; height: 100%; object-fit: cover; }
.bd { padding: 12px 14px 14px; display: flex; flex-direction: column; gap: 3px; }
.imp { display: flex; justify-content: space-between; align-items: baseline; margin-top: 8px; padding-top: 8px; border-top: 1px solid var(--line); }
.imp span { color: var(--mu); font-size: 13px; } .imp b { font-size: 18px; }
.more { color: var(--ac); font-size: 13px; margin-top: 6px; }
</style>
