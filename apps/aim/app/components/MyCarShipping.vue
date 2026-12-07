<template>
  <div class="ship" :aria-label="'Shipping and documents ' + car.no">
    <template v-if="rows.length">
      <h3>Shipping</h3>
      <div v-for="r in rows" :key="r[0]" class="kv"><span>{{ r[0] }}</span><b>{{ r[1] }}</b></div>
    </template>
    <div v-if="car.money && Number(car.money.outstanding) > 0" class="pay">
      <div><b>{{ yen(car.money.outstanding) }}</b> still to pay<div class="muted small">{{ payNote }}</div></div>
      <NuxtLink to="/payments" class="btn sm">Invoice and payment slip</NuxtLink>
    </div>
    <template v-if="papers.length">
      <h3>My documents</h3>
      <div v-for="d in papers" :key="d.id" class="doc" :class="{ locked: d.locked }">
        <div class="info"><b>{{ d.name }}</b><div v-if="d.locked" class="muted small">Available after your deposit is received</div></div>
        <span v-if="d.locked" class="chip">Locked</span>
        <button v-else type="button" class="btn ghost sm" @click="open(d)">Open</button>
      </div>
      <p class="muted small" style="margin-top: 6px">These are soft copies. You need the original documents to collect the car at the port: we send them by courier once the full amount is received.</p>
    </template>
    <template v-if="photos.length">
      <h3>Port photos</h3>
      <div class="photos">
        <button v-for="d in photos" :key="d.id" type="button" class="pic" :aria-label="'Open ' + d.name" @click="open(d)"><img v-if="urls[d.path]" :src="urls[d.path]" :alt="d.name" /></button>
      </div>
    </template>
    <div v-if="err" class="err">{{ err }}</div>
  </div>
</template>

<script setup lang="ts">
// One of the dealer's own cars: shipment, what is left to pay, documents and port photos. Everything comes from my_cars().
import { shipDate } from '@aim/core'

const props = defineProps<{ car: any }>()
const db = useDb()
const err = ref('')
const urls = reactive<Record<string, string>>({})
const yen = (v: unknown) => '¥' + Math.round(Number(v)).toLocaleString('en-US')
const day = (d: string) => shipDate(d, false)
const rows = computed(() => {
  const s = props.car.shipment
  if (!s) return [] as [string, string][]
  const out: [string, string | null][] = [['Vessel', s.vessel], ['Port of loading', s.port], ['Expected shipment (ETD)', shipDate(s.etd, s.etd_month)], ['Expected arrival (ETA)', shipDate(s.eta, s.eta_month)], ['B/L number', s.bl_no],
    ['Original documents', s.originals_sent_on ? `Sent ${day(s.originals_sent_on)} by ${s.courier === 'Other' ? 'courier' : s.courier}, tracking ${s.tracking_no}` : null]]
  return out.filter((r): r is [string, string] => !!r[1])
})
const payNote = computed(() => {
  const m = props.car.money
  if (Number(m.deposit_left) > 0) return `Deposit of ${yen(m.deposit_left)}${m.deposit_due ? ' due ' + day(m.deposit_due) : ''}`
  return m.balance_due ? 'Balance due ' + day(m.balance_due) : 'The balance due date is set when the arrival date is known'
})
const papers = computed(() => (props.car.docs || []).filter((d: any) => d.kind !== 'photo'))
const photos = computed(() => (props.car.docs || []).filter((d: any) => d.kind === 'photo' && d.path))
async function pictures() {
  const need = photos.value.map((d: any) => d.path).filter((p: string) => !urls[p])
  if (need.length) for (const x of (await db.storage.from('car-files').createSignedUrls(need, 3600)).data || []) if (x.signedUrl && x.path) urls[x.path] = x.signedUrl
}
async function open(d: any) { err.value = ''; try { await openCarFile(db, d.path) } catch (e: any) { err.value = e.message } }
watch(photos, pictures)
onMounted(pictures)
</script>

<style scoped>
.ship { min-width: 0; }
h3 { font-size: 13.5px; margin: 12px 0 4px; }
.kv { display: flex; justify-content: space-between; gap: 12px; padding: 6px 0; border-bottom: 1px solid var(--line); font-size: 13px; }
.kv b { text-align: right; overflow-wrap: anywhere; min-width: 0; }
.pay { display: flex; flex-wrap: wrap; gap: 10px; justify-content: space-between; align-items: center; background: var(--s2); border-radius: 10px; padding: 10px 12px; margin-top: 10px; }
.pay .btn { display: inline-flex; align-items: center; }
.doc { display: flex; gap: 10px; justify-content: space-between; align-items: center; padding: 8px 0; border-bottom: 1px solid var(--line); }
.info { min-width: 0; overflow-wrap: anywhere; } .locked .info { opacity: .65; }
.photos { display: grid; grid-template-columns: repeat(auto-fill, minmax(88px, 1fr)); gap: 8px; }
.pic { aspect-ratio: 4 / 3; border-radius: 8px; overflow: hidden; background: var(--s2); border: 0; padding: 0; cursor: pointer; } .pic img { width: 100%; height: 100%; object-fit: cover; display: block; }
</style>
