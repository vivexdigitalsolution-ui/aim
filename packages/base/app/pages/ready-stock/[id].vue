<template>
  <div>
    <BackLink to="/ready-stock">Ready stock</BackLink>
    <div v-if="err" class="err" style="margin-top: 10px">{{ err }}</div>
    <div v-if="loading" class="muted" style="margin-top: 14px"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!car" class="card muted" style="margin-top: 14px">This car is no longer available.</div>

    <div v-else class="rsd">
      <div>
        <div class="card" style="padding: 10px">
          <div class="hero"><img v-if="photos[pi]" :src="photos[pi]" alt="" /><span v-else class="muted">no photo</span></div>
          <div v-if="photos.length > 1" class="thumbs"><img v-for="(p, i) in photos" :key="p" :src="p" :class="{ on: i === pi }" loading="lazy" alt="" @click="pi = i" /></div>
        </div>
        <div v-if="car.sheet" class="card" style="margin-top: 14px">
          <h2>Auction sheet</h2>
          <a :href="car.sheet" target="_blank" rel="noopener"><img v-if="!isPdf(car.sheet)" :src="car.sheet" class="sheet" loading="lazy" alt="Auction sheet" /><span v-else class="btn ghost sm">Open the auction sheet (PDF)</span></a>
        </div>
      </div>

      <div class="grid" style="align-content: start">
        <div class="card">
          <div class="muted small">Ready stock · in Japan · CIF</div>
          <h1 style="margin-top: 4px">{{ car.brand }} {{ car.model }}</h1>
          <div class="toprow">
            <div>
              <div class="muted small">Price (CIF Malaysia)</div>
              <div class="price" style="margin-top: 0">{{ shown(car.price_jpy) }}</div>
              <div class="muted small">{{ cur === 'JPY' ? rm(car.price_jpy) : '¥' + Number(car.price_jpy).toLocaleString('en-US') }}<template v-if="rate"> at ¥1 = RM {{ rate }}</template></div>
            </div>
            <div class="cur" role="group" aria-label="Currency"><button :class="{ on: cur === 'RM' }" @click="setCur('RM')">RM</button><button :class="{ on: cur === 'JPY' }" @click="setCur('JPY')">¥</button></div>
          </div>
          <div v-if="car.note" class="small" style="margin-top: 8px">{{ car.note }}</div>
          <div v-if="isStaff" class="buybox">
            <div class="small"><span v-if="car.public" class="chip ok">Shown to dealers</span><span v-else class="chip">Not shown to dealers</span> <span v-if="car.reserved" class="chip warn">Reserved</span></div>
            <NuxtLink v-if="isHub" to="/stock" class="ac small">Change the price, photos or this switch in Japan › Stock</NuxtLink>
          </div>

          <div v-if="canAsk" class="buybox">
            <template v-if="mine">
              <b>You asked to buy this car</b>
              <div class="muted small">{{ LABEL[mine.status] || mine.status }} · {{ fmtMytDateTime(mine.created_at) }}<template v-if="mine.team_note"> · {{ mine.team_note }}</template></div>
            </template>
            <template v-else-if="car.reserved"><div class="muted small">This car is reserved for another dealer.</div></template>
            <template v-else>
              <input v-model="note" placeholder="Note to our team (optional)" />
              <button class="btn" :disabled="busy" @click="ask">Submit buy</button>
              <div v-if="askErr" class="err small">{{ askErr }}</div>
            </template>
          </div>
        </div>

        <div class="card">
          <h2>Import price breakdown</h2>
          <ImportCalc :car="calcCar" :price-jpy="car.price_jpy || 0" lock-price cif-included price-note="(the CIF price: freight and agent fee are already inside it)" @result="calc = $event" />
        </div>

        <div class="card">
          <h2>Details</h2>
          <table class="spec"><tr v-for="r in specs" :key="r[0]"><td>{{ r[0] }}</td><td class="r">{{ r[1] }}</td></tr></table>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const route = useRoute()
const { rate, loadRate, rm } = useRate()
const { profile, isStaff, isPartnerRole } = useAuth()
const isHub = useRuntimeConfig().public.hub === true
const car = ref<any>(null), loading = ref(true), err = ref(''), pi = ref(0), cur = ref<'RM' | 'JPY'>('RM')
const calc = ref<any>(null), mine = ref<any>(null), note = ref(''), busy = ref(false), askErr = ref('')
const LABEL: Record<string, string> = { open: 'Waiting for our team', reserved: 'Reserved for you: our team will contact you', closed: 'Closed' }
const canAsk = computed(() => profile.value?.role === 'ap_holder' || isPartnerRole.value)
const photos = computed<string[]>(() => (Array.isArray(car.value?.photos) ? car.value.photos : []))
const isPdf = (u: string) => /\.pdf(\?|$)/i.test(u)
const shown = (jpy: number) => (cur.value === 'JPY' ? '¥' + Math.round(jpy).toLocaleString('en-US') : rm(jpy))
function setCur(c: 'RM' | 'JPY') { cur.value = c; try { localStorage.setItem('cars-currency', c) } catch { /* private mode */ } }
// what the import price breakdown reads from the car
const calcCar = computed(() => ({ brand: car.value.brand, model: car.value.model, mfg_year: car.value.mfg_year, mfg_month: car.value.first_reg_month, engine_cc: car.value.engine_cc, vehicle_type: car.value.vehicle_type, chassis_no: car.value.chassis_no, grade: car.value.grade }))
const specs = computed(() => {
  const c = car.value
  return ([['Year', c.mfg_year ? c.mfg_year + (c.first_reg_month ? '/' + String(c.first_reg_month).padStart(2, '0') : '') : null], ['Mileage', c.mileage_km != null ? Number(c.mileage_km).toLocaleString('en-US') + ' km' : null], ['Grade', c.grade], ['Engine', c.engine_cc ? Number(c.engine_cc).toLocaleString('en-US') + ' cc' : null], ['Transmission', c.transmission], ['Colour', c.color], ['Chassis number', c.chassis_no]] as [string, string | null][]).filter((r) => r[1])
})
async function loadMine() {
  if (!canAsk.value) return
  const r = await db.from('stock_requests').select('*').eq('file_id', route.params.id as string).in('status', ['open', 'reserved']).order('created_at', { ascending: false }).limit(1)
  mine.value = r.error ? null : r.data?.[0] || null
}
async function ask() {
  busy.value = true; askErr.value = ''
  const r = await db.rpc('stock_buy_request', { p_file: car.value.id, p_note: note.value.trim() || null })
  busy.value = false
  if (r.error) { askErr.value = /stock_buy_request|schema cache/.test(r.error.message) ? 'Buying is not ready yet: please ask our team on WhatsApp.' : r.error.message; return }
  note.value = ''; await loadMine()
}
onMounted(async () => {
  try { const c = localStorage.getItem('cars-currency'); if (c === 'RM' || c === 'JPY') cur.value = c } catch { /* private mode */ }
  try {
    await loadRate().catch(() => {})
    const { data, error } = await db.rpc('ready_stock_get', { p_id: route.params.id as string })
    if (error) throw error
    car.value = data || null
    if (data) loadMine()
  } catch (e: any) { err.value = /ready_stock_get|schema cache/.test(String(e.message)) ? 'Ready stock is not set up yet.' : e.message } finally { loading.value = false }
})
</script>

<style scoped>
.rsd { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 14px; margin-top: 14px; }
@media (max-width: 900px) { .rsd { grid-template-columns: 1fr; } }
.hero { aspect-ratio: 4 / 3; background: var(--s2); border-radius: 12px; overflow: hidden; display: grid; place-items: center; } .hero img { width: 100%; height: 100%; object-fit: cover; display: block; }
.thumbs { display: flex; gap: 6px; margin-top: 8px; overflow-x: auto; } .thumbs img { width: 76px; height: 56px; object-fit: cover; border-radius: 8px; border: 2px solid transparent; cursor: pointer; flex: none; } .thumbs img.on { border-color: var(--ac); }
.sheet { width: 100%; border-radius: 8px; display: block; margin-top: 8px; }
.toprow { display: flex; justify-content: space-between; align-items: flex-start; gap: 10px; margin-top: 8px; }
.price { font-size: 26px; font-weight: 800; }
.cur { display: inline-flex; align-self: flex-start; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
.cur button { background: transparent; border: 0; color: inherit; padding: 6px 14px; cursor: pointer; font-weight: 600; } .cur button.on { background: var(--ac); color: #fff; }
.spec { width: 100%; border-collapse: collapse; margin-top: 8px; } .spec td { padding: 7px 0; border-bottom: 1px solid var(--line); } .spec td:first-child { color: var(--mu); } .r { text-align: right; }
.buybox { display: grid; gap: 8px; margin-top: 12px; padding: 12px; background: var(--s2); border-radius: 12px; }
</style>
