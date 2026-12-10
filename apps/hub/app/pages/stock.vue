<template>
  <div>
    <h1>Stock</h1>
    <p class="sub">PAW-J cars we already own. Set the selling price (CIF for Malaysia, FOB for other countries), reserve a car for a dealer, or sell it. A sale becomes a normal dealer order on the same car file. Admin and manager only.</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in TABS" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }} <small>{{ counts[t.key] || 0 }}</small></span>
      <span class="grow" />
      <input v-model="q" class="search" placeholder="Search car, chassis, number" />
      <button class="btn ghost sm" @click="load">Refresh</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list.length && !err" class="card muted">No cars here.</div>

    <div class="grid">
      <div v-for="c in list" :key="c.id" class="card">
        <div class="row">
          <div style="min-width: 0">
            <b>{{ [c.brand, c.model, c.mfg_year].filter(Boolean).join(' ') }}</b>
            <div class="muted small">{{ c.no }} · {{ [c.auction_house, c.lot_no ? 'lot ' + c.lot_no : null, c.grade ? 'grade ' + c.grade : null, c.mileage_km != null ? Number(c.mileage_km).toLocaleString('en-US') + ' km' : null, c.chassis_no].filter(Boolean).join(' · ') }}</div>
          </div>
          <span class="chip" :class="state(c).cls">{{ state(c).label }}</span>
        </div>
        <div class="kv"><span>Bought</span><b>{{ c.won_at ? fmtMytDateTime(c.won_at).slice(0, 11) : '—' }} · cost {{ yen(c.cost_jpy) }}</b></div>

        <div v-if="c.in_stock" class="price">
          <label class="f">Selling price (¥)<NumInput v-model="ed[c.id].price" /></label>
          <label class="f">Basis<select v-model="ed[c.id].basis"><option value="cif">CIF (Malaysia)</option><option value="fob">FOB (other countries)</option></select></label>
          <button class="btn ghost sm" :disabled="busy === c.id || !changed(c)" @click="savePrice(c)">Save price</button>
        </div>
        <div v-else class="kv"><span>Sold for</span><b>{{ yen(c.sell_price_jpy) }} {{ (c.sell_basis || 'cif').toUpperCase() }} · {{ c.sold_to }}</b></div>

        <div v-if="c.in_stock" class="pub">
          <label class="chk"><input type="checkbox" :checked="c.public" :disabled="busy === c.id" @change="setPublic(c, $event)" /> Show to dealers (Ready stock)</label>
          <span v-if="c.requests" class="chip warn">{{ c.requests }} request{{ c.requests > 1 ? 's' : '' }}</span>
          <span class="grow" />
          <button class="btn ghost sm" @click="toggleDet(c)">{{ detFor === c.id ? 'Close details' : 'Photos and details' }}</button>
        </div>
        <div v-if="detFor === c.id" class="form det">
          <div style="grid-column: 1 / -1">
            <div class="muted small" style="margin-bottom: 6px">Photos: the first is the cover. {{ dd.photos.length }} added.</div>
            <div class="ths">
              <div v-for="(p, i) in dd.photos" :key="p" class="th"><img :src="p" alt="" /><div class="tb"><button type="button" :disabled="i === 0" title="Move earlier" @click="movePhoto(c, i, -1)">‹</button><button type="button" :disabled="i === dd.photos.length - 1" title="Move later" @click="movePhoto(c, i, 1)">›</button><button type="button" title="Remove" @click="removePhoto(c, i)">×</button></div></div>
            </div>
            <label class="btn ghost sm up">Add photos<input type="file" accept="image/jpeg,image/png,image/webp" multiple hidden @change="addPhotos(c, $event)" /></label>
          </div>
          <div style="grid-column: 1 / -1">
            <div class="muted small" style="margin-bottom: 6px">Auction sheet (image or PDF)</div>
            <a v-if="dd.sheet" :href="dd.sheet" target="_blank" rel="noopener" class="small ac">Open the sheet</a>
            <button v-if="dd.sheet" type="button" class="btn ghost sm" @click="removeSheet(c)">Remove</button>
            <label class="btn ghost sm up">{{ dd.sheet ? 'Replace' : 'Upload the sheet' }}<input type="file" accept="image/jpeg,image/png,image/webp,application/pdf" hidden @change="addSheet(c, $event)" /></label>
          </div>
          <label class="f">Month first registered<select v-model="dd.first_reg_month"><option :value="null">—</option><option v-for="m in 12" :key="m" :value="m">{{ m }}</option></select></label>
          <label class="f">Engine (cc)<NumInput v-model="dd.engine_cc" /></label>
          <label class="f">Transmission<input v-model="dd.transmission" placeholder="AT, CVT, MT" /></label>
          <label class="f">Colour<input v-model="dd.color" /></label>
          <label class="f">Grade<input v-model="dd.grade" /></label>
          <label class="f">Mileage (km)<NumInput v-model="dd.mileage_km" /></label>
          <label class="f">Vehicle type (sets the duty)<select v-model="dd.vehicle_type"><option :value="null">—</option><option value="car">Saloon (sedan, hatchback, coupe)</option><option value="non_car">Non-saloon (MPV, SUV, pick-up, van)</option></select></label>
          <label class="f" style="grid-column: 1 / -1">Note shown to dealers<textarea v-model="dd.note" rows="2" /></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; grid-column: 1 / -1">
            <button class="btn sm" :disabled="busy === c.id" @click="saveDetails(c)">Save details</button>
            <span v-if="saved === c.id" class="okmsg">Saved</span>
          </div>
        </div>

        <div v-if="sellFor === c.id" class="form">
          <label class="f">Dealer<select v-model="sf.dealer"><option :value="null">Choose the dealer</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select></label>
          <label class="f">Selling price (¥)<NumInput v-model="sf.price" /></label>
          <label class="f">Basis<select v-model="sf.basis"><option value="cif">CIF (Malaysia)</option><option value="fob">FOB (other countries)</option></select></label>
          <label class="f">Deposit asked (¥)<NumInput v-model="sf.deposit" /></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; grid-column: 1 / -1">
            <button class="btn sm" :disabled="busy === c.id || !sf.dealer || !sf.price" @click="sell(c)">Sell and make the dealer order</button>
            <button class="btn ghost sm" @click="sellFor = ''">Cancel</button>
          </div>
        </div>
        <div v-else-if="resFor === c.id" class="form">
          <label class="f">Reserve for<select v-model="rf"><option :value="null">Choose the dealer</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select></label>
          <div class="row wrap" style="gap: 6px; justify-content: flex-start; align-items: end">
            <button class="btn sm" :disabled="busy === c.id || !rf" @click="reserve(c, rf)">Reserve</button>
            <button class="btn ghost sm" @click="resFor = ''">Cancel</button>
          </div>
        </div>
        <div v-else class="row wrap" style="gap: 6px; justify-content: flex-start; margin-top: 10px">
          <button v-if="c.in_stock" class="btn sm" @click="openSell(c)">Sell to a dealer</button>
          <button v-if="c.in_stock && !c.reserved_dealer_id" class="btn ghost sm" @click="resFor = c.id; rf = null">Reserve</button>
          <button v-if="c.in_stock && c.reserved_dealer_id" class="btn ghost sm" :disabled="busy === c.id" @click="reserve(c, null)">Release</button>
          <NuxtLink :to="'/japan/' + c.id" class="btn ghost sm">Open car file</NuxtLink>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const { yen } = useJp()
const rows = ref<any[]>([]), dealers = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref(''), tab = ref('in'), q = ref('')
const ed = reactive<Record<string, { price: number | null; basis: string }>>({})
const sellFor = ref(''), resFor = ref(''), rf = ref<string | null>(null)
// ── photos, auction sheet and the details the dealer's import price needs ──
const detFor = ref(''), saved = ref('')
const dd = reactive<{ photos: string[]; sheet: string; first_reg_month: number | null; engine_cc: number | null; transmission: string; color: string; grade: string; mileage_km: number | null; vehicle_type: string | null; note: string }>(
  { photos: [], sheet: '', first_reg_month: null, engine_cc: null, transmission: '', color: '', grade: '', mileage_km: null, vehicle_type: null, note: '' })
const BUCKET = 'stock-cars'
function toggleDet(c: any) {
  if (detFor.value === c.id) { detFor.value = ''; return }
  detFor.value = c.id; saved.value = ''
  Object.assign(dd, { photos: [...(c.photos || [])], sheet: c.sheet || '', first_reg_month: c.first_reg_month ?? null, engine_cc: c.engine_cc ?? null, transmission: c.transmission || '', color: c.color || '', grade: c.grade || '', mileage_km: c.mileage_km ?? null, vehicle_type: c.vehicle_type || null, note: c.note || '' })
}
const pathOf = (url: string) => decodeURIComponent(url.split(`/object/public/${BUCKET}/`)[1] || '')
async function upload(c: any, file: File) {
  if (file.size > 10 * 1024 * 1024) throw new Error(`${file.name} is larger than 10 MB`)
  const ext = (file.name.split('.').pop() || 'jpg').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5)
  const path = `${c.id}/${Date.now()}-${Math.random().toString(36).slice(2, 7)}.${ext}`
  const up = await db.storage.from(BUCKET).upload(path, file, { contentType: file.type })
  if (up.error) throw up.error
  return db.storage.from(BUCKET).getPublicUrl(path).data.publicUrl as string
}
const keep = (c: any, patch: Record<string, unknown>) => run(c, () => db.rpc('stock_set_details', { p_file: c.id, p: patch }))
async function addPhotos(c: any, ev: Event) {
  const input = ev.target as HTMLInputElement, files = [...(input.files || [])]
  input.value = ''
  if (!files.length) return
  busy.value = c.id; err.value = ''
  try {
    for (const f of files) dd.photos.push(await upload(c, f))
    const { error } = await db.rpc('stock_set_details', { p_file: c.id, p: { photos: dd.photos } })
    if (error) throw error
    await load(); keepOpen(c)
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
async function movePhoto(c: any, i: number, by: number) {
  const a = [...dd.photos], j = i + by
  if (j < 0 || j >= a.length) return
  ;[a[i], a[j]] = [a[j]!, a[i]!]
  dd.photos = a
  await keep(c, { photos: a }); keepOpen(c)
}
async function removePhoto(c: any, i: number) {
  const url = dd.photos[i]!
  dd.photos = dd.photos.filter((_, k) => k !== i)
  await keep(c, { photos: dd.photos })
  const p = pathOf(url); if (p) db.storage.from(BUCKET).remove([p])
  keepOpen(c)
}
async function addSheet(c: any, ev: Event) {
  const input = ev.target as HTMLInputElement, f = input.files?.[0]
  input.value = ''
  if (!f) return
  busy.value = c.id; err.value = ''
  try {
    dd.sheet = await upload(c, f)
    const { error } = await db.rpc('stock_set_details', { p_file: c.id, p: { sheet: dd.sheet } })
    if (error) throw error
    await load(); keepOpen(c)
  } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
async function removeSheet(c: any) {
  const p = pathOf(dd.sheet); dd.sheet = ''
  await keep(c, { sheet: '' }); if (p) db.storage.from(BUCKET).remove([p])
  keepOpen(c)
}
async function saveDetails(c: any) {
  await keep(c, { first_reg_month: dd.first_reg_month ?? '', engine_cc: dd.engine_cc ?? '', transmission: dd.transmission, color: dd.color, grade: dd.grade, mileage_km: dd.mileage_km ?? '', vehicle_type: dd.vehicle_type ?? '', note: dd.note })
  if (!err.value) { saved.value = c.id; keepOpen(c) }
}
/** load() rebuilds the list: put the open panel back with what is typed in it */
function keepOpen(c: any) { detFor.value = c.id }
async function setPublic(c: any, ev: Event) {
  const box = ev.target as HTMLInputElement, on = box.checked
  busy.value = c.id; err.value = ''
  const { error } = await db.rpc('stock_set_public', { p_file: c.id, p_on: on })
  busy.value = ''
  if (error) { err.value = error.message; box.checked = !on; return }
  c.public = on
}
const sf = reactive<{ dealer: string | null; price: number | null; basis: string; deposit: number | null }>({ dealer: null, price: null, basis: 'cif', deposit: null })

const state = (c: any) => (!c.in_stock ? { label: 'Sold', cls: '' } : c.reserved_dealer_id ? { label: 'Reserved: ' + c.reserved_name, cls: 'warn' } : { label: 'In stock', cls: 'ok' })
const GROUP: Record<string, (c: any) => boolean> = { in: (c) => c.in_stock && !c.reserved_dealer_id, res: (c) => c.in_stock && !!c.reserved_dealer_id, sold: (c) => !c.in_stock, all: () => true }
const TABS = [{ key: 'in', label: 'In stock' }, { key: 'res', label: 'Reserved' }, { key: 'sold', label: 'Sold' }, { key: 'all', label: 'All' }]
const counts = computed(() => Object.fromEntries(Object.entries(GROUP).map(([k, fn]) => [k, rows.value.filter(fn).length])))
const list = computed(() => {
  const s = q.value.trim().toLowerCase()
  return rows.value.filter(GROUP[tab.value]!).filter((c) => !s || [c.brand, c.model, c.chassis_no, c.no, c.lot_no].filter(Boolean).join(' ').toLowerCase().includes(s))
})
const changed = (c: any) => Number(ed[c.id]?.price || 0) !== Number(c.sell_price_jpy || 0) || ed[c.id]?.basis !== (c.sell_basis || 'cif')

async function load() {
  loading.value = true; err.value = ''
  try {
    const [r, d] = await Promise.all([db.rpc('stock_list'), db.rpc('jp_dealers')])
    if (r.error) throw r.error
    rows.value = (r.data as any[]) || []
    dealers.value = (d.data as any[]) || []
    for (const c of rows.value) ed[c.id] = { price: c.sell_price_jpy ? Number(c.sell_price_jpy) : null, basis: c.sell_basis || 'cif' }
  } catch (e: any) { err.value = /stock_list|schema cache/.test(String(e.message)) ? 'The Stock page is not set up yet: run database files 116 and 117.' : e.message } finally { loading.value = false }
}
async function run(c: any, fn: () => PromiseLike<{ error: any }>) {
  busy.value = c.id; err.value = ''
  try { const { error } = await fn(); if (error) throw error; await load() } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
const savePrice = (c: any) => run(c, () => db.rpc('stock_set_price', { p_file: c.id, p_price: ed[c.id]!.price, p_basis: ed[c.id]!.basis }))
const reserve = (c: any, dealer: string | null) => run(c, () => db.rpc('stock_reserve', { p_file: c.id, p_dealer: dealer })).then(() => { resFor.value = '' })
function openSell(c: any) { sellFor.value = c.id; Object.assign(sf, { dealer: c.reserved_dealer_id || null, price: ed[c.id]?.price || null, basis: ed[c.id]?.basis || 'cif', deposit: null }) }
async function sell(c: any) {
  if (!await askYes(`Sell ${[c.brand, c.model].filter(Boolean).join(' ')} for ${yen(sf.price)} ${sf.basis.toUpperCase()}? It becomes a dealer order on the car file ${c.no}.`, { title: 'Sell from stock', ok: 'Sell', cancel: 'Go back' })) return
  await run(c, () => db.rpc('stock_sell', { p_file: c.id, p_dealer: sf.dealer, p_price: sf.price, p_basis: sf.basis, p_deposit: sf.deposit }))
  sellFor.value = ''
}
onMounted(load)
</script>

<style scoped>
.search { height: 34px; max-width: 240px; font-size: 13px; }
.kv { display: flex; justify-content: space-between; gap: 10px; padding: 8px 0 0; font-size: 13.5px; } .kv span { color: var(--mu); }
.price { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) auto; gap: 10px; align-items: end; margin-top: 10px; }
.form { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 10px; background: var(--s2); border-radius: 10px; padding: 12px; margin-top: 10px; }
.pub { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; margin-top: 12px; padding-top: 10px; border-top: 1px solid var(--line); }
.chk { display: inline-flex; align-items: center; gap: 8px; cursor: pointer; } .chk input { width: auto; height: auto; }
.ths { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 8px; }
.th { width: 104px; } .th img { width: 104px; height: 78px; object-fit: cover; border-radius: 8px; display: block; border: 1px solid var(--line); }
.tb { display: flex; gap: 3px; margin-top: 3px; } .tb button { flex: 1; height: 26px; border: 1px solid var(--line); background: var(--s); color: inherit; border-radius: 6px; cursor: pointer; } .tb button:disabled { opacity: .35; cursor: default; }
.up { cursor: pointer; display: inline-flex; align-items: center; }
.btn.sm { height: 32px; padding: 0 12px; font-size: 13px; display: inline-flex; align-items: center; }
@media (max-width: 600px) { .price { grid-template-columns: 1fr 1fr; } .price .btn { grid-column: 1 / -1; } .search { max-width: none; flex: 1 1 100%; } }
</style>
