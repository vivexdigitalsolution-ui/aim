<template>
  <div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list" class="card">
      <h2>This link is not valid</h2>
      <p class="muted" style="margin: 6px 0 0">Please ask us for the link again.</p>
    </div>
    <LinkEnded v-else-if="list.expired" :whatsapp="list.whatsapp" />

    <template v-else>
      <h1>Cars picked for {{ list.label }}</h1>
      <p class="sub">One price for each car: shipped to Malaysia and ready to register. Tap a car to see its price, or WhatsApp us about the one you like. This page is open for {{ endsIn }} more.</p>
      <div v-if="!list.items.length" class="card muted">Every car on this page has closed. Please contact us for the newest cars.</div>

      <div class="grid pl">
        <div v-for="c in list.items" :key="c.lot_id" class="card car">
          <NuxtLink :to="`/w/${token}/${c.lot_id}`" class="lk">
            <div class="ph shield"><img v-if="c.photo" :src="c.photo" loading="lazy" alt="" /><span v-else class="muted small">no photo</span></div>
            <div class="bd">
              <div><span v-if="c.kind === 'one_price'" class="kb">One price</span> <b>{{ c.title }}</b></div>
              <div class="muted small">{{ [c.year, c.km != null ? c.km.toLocaleString('en-US') + ' km' : null, c.grade ? 'Grade ' + grade(c.grade) : null].filter(Boolean).join(' · ') }}</div>
              <div class="muted small">{{ c.venue }}<template v-if="c.closes_at"> · {{ c.kind === 'one_price' ? 'offer ends in' : 'closes in' }} {{ left(c.closes_at) }}</template></div>
              <div class="imp"><span>Total import price</span><b>RM {{ n(c.total_myr) }}</b></div>
            </div>
          </NuxtLink>
          <div class="act">
            <NuxtLink :to="`/w/${token}/${c.lot_id}`" class="btn ghost sm det">See the price</NuxtLink>
            <WaButton v-if="waDigits" :href="waFor(c)" sm>WhatsApp</WaButton>
          </div>
        </div>
      </div>
      <p class="muted small" style="margin-top: 16px">The price is a guide at today's rates. It includes the car, shipping, import duty, and the port and transport fees. The final price is set at the auction.</p>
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
const list = ref<any>(null), loading = ref(true)
const grade = (g: string) => String(g).trim().replace(/^(\d+(?:\.\d+)?)[A-Z]$/, '$1')      // 4.5B is shown as 4.5
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
const endsIn = computed(() => (list.value?.expires_at ? timeLeft(list.value.expires_at, now.value).label : ''))
const waDigits = computed(() => String(list.value?.whatsapp || '').replace(/[^0-9]/g, ''))
// the message names the customer and the car and carries the car's page, so whoever answers knows which car without asking
const waFor = (c: any) => `https://wa.me/${waDigits.value}?text=${encodeURIComponent(`Hi, I am ${list.value.label}. I am interested in ${c.title}${c.year ? ', ' + c.year : ''}. Total import price RM ${n(c.total_myr)}.\n${location.origin}/w/${token}/${c.lot_id}`)}`
onMounted(async () => {
  try { const { data } = await db.rpc('walkin_get', { p_token: token }); list.value = data } catch { list.value = null } finally { loading.value = false }
})
</script>

<style scoped>
.pl { grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); }
.car { padding: 0; overflow: hidden; display: flex; flex-direction: column; color: inherit; }
.lk { display: flex; flex-direction: column; text-decoration: none; color: inherit; flex: 1; }
.ph { aspect-ratio: 4 / 3; background: var(--s2); display: grid; place-items: center; overflow: hidden; position: relative; }
.ph img { width: 100%; height: 100%; object-fit: cover; }
.bd { padding: 12px 14px 14px; display: flex; flex-direction: column; gap: 3px; }
.imp { display: flex; justify-content: space-between; align-items: baseline; margin-top: 8px; padding-top: 8px; border-top: 1px solid var(--line); }
.imp span { color: var(--mu); font-size: 13px; } .imp b { font-size: 19px; color: var(--ac); }
.kb { display: inline-block; font-size: 11px; font-weight: 700; padding: 2px 9px; border-radius: 999px; background: var(--ac); color: var(--onac, #1a0b05); margin-right: 4px; }
.act { display: flex; gap: 8px; padding: 0 14px 14px; }
.act :deep(.wab) { flex: 1; min-width: 0; }
.det { flex: 1; display: inline-flex; align-items: center; justify-content: center; box-sizing: border-box; height: 40px; text-decoration: none; }
.car:hover .det { border-color: var(--ac); color: var(--ac); }
</style>
