<template>
  <div class="om nwo">
    <BackLink to="/sales-orders">Sales orders</BackLink>
    <h1>New order</h1>
    <p class="sub">Key in an order taken by phone or WhatsApp, or a car PAW-J bought for its own stock. A bid placed in the app already has its own file: open it from Bid &amp; Buy or from "Won bids without an order" on the Sales orders page.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else novalidate @submit.prevent="saveCar">
      <div class="nwseg" role="radiogroup" aria-label="Type of order">
        <button v-for="k in KINDS" :key="k.key" type="button" role="radio" :aria-checked="kind === k.key" :class="{ on: kind === k.key }" @click="setKind(k.key)">{{ k.label }}</button>
      </div>
      <p class="muted small nwnote">{{ kind === 'dealer' ? 'An AP holder wants a car in yen. This makes the car file and the order.' : 'PAW-J buys the car first. No dealer yet: when a buyer is found, open the car file and enter the dealer and their price.' }}</p>

      <div class="card nwcard" aria-label="Car">
        <h3 class="nwsub">Car</h3>
        <div class="nwseg" role="tablist" aria-label="How to enter the car">
          <button type="button" role="tab" :aria-selected="!byHand" :class="{ on: !byHand }" @click="byHand = false">Pick from car list</button>
          <button type="button" role="tab" :aria-selected="byHand" :class="{ on: byHand }" @click="typeByHand">Type by hand</button>
        </div>
        <template v-if="!byHand">
          <label class="f">Search make, model or lot number<input v-model="lotQ" @input="searchLots" /></label>
          <div v-if="found.length" class="nwfound"><button v-for="l in found" :key="l.id" type="button" @click="useLot(l)"><b>{{ l.brand }} {{ l.model }}</b> <span class="muted small">{{ [l.mfg_year, l.venue, 'lot ' + l.lot_no, l.auction_date].filter(Boolean).join(' · ') }}</span></button></div>
          <div v-else-if="lotQ.trim().length > 1 && searched" class="muted small">Not in the car list. Use "Type by hand".</div>
          <div v-if="form.lot_id" class="okmsg">Picked from the car list. Check the details below.</div>
        </template>
        <div class="nwgrid">
          <label class="f">Make<input v-model="form.brand" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Model<input v-model="form.model" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Grade<input v-model="form.grade" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Model code<input v-model="form.model_code" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Year<input v-model="form.mfg_year" inputmode="numeric" /></label>
          <label class="f">First registration month<select v-model="form.first_reg_month"><option :value="null">Choose</option><option v-for="m in 12" :key="m" :value="m">{{ String(m).padStart(2, '0') }}</option></select></label>
          <label class="f">Chassis number<input v-model="form.chassis_no" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Engine number<input v-model="form.engine_no" class="nwup" autocapitalize="characters" /></label>
          <label class="f">Engine size (cc)<NumInput v-model="form.engine_cc" /></label>
          <label class="f">Fuel<input v-model="form.fuel" /></label>
          <label class="f">Colour<input v-model="form.color" /></label>
          <label class="f">Colour code<input v-model="form.color_code" /></label>
          <label class="f">Mileage (km)<NumInput v-model="form.mileage_km" /></label>
          <label class="f">Seats<NumInput v-model="form.seats" /></label>
          <label class="f">Alive shaken / number plate
            <select v-model="form.plate_shaken"><option :value="null">Choose</option><option value="have">Have</option><option value="none">Don't have</option></select>
            <span class="muted small">Decides whether the port step needs the deregistration.</span></label>
        </div>

      </div>

      <div class="card nwcard" aria-label="Auction">
        <h3 class="nwsub">Auction</h3>
        <div class="nwgrid">
          <label v-if="platforms.length" class="f">Auction platform<select v-model="form.platform_id" @change="form.venue_id = null; form.location = ''"><option :value="null">Choose</option><option v-for="p in platforms" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
          <label v-else class="f">Auction platform<input v-model="form.auction_house" /><span class="muted small">{{ platformErr || 'No platforms set up yet. Add them in Payables, Payees.' }}</span></label>
          <label v-if="platform && platform.venues.length" class="f">Venue<select v-model="form.venue_id"><option :value="null">Choose</option><option v-for="v in platform.venues" :key="v.id" :value="v.id">{{ v.name }}</option></select></label>
          <label v-else-if="platform" class="f">Car location<input v-model="form.location" placeholder="Where the car is" /></label>
          <label class="f">Lot number<input v-model="form.lot_no" /></label>
          <label class="f">Auction date<input v-model="form.auction_date" type="date" /></label>
          <label class="f">Bought by<select v-model="form.bought"><option value="">Choose</option><option value="bid">Bidding</option><option value="buy">One price</option></select></label>
          <label class="f">Payment due date<input v-model="form.auction_due" type="date" @input="dueTouched = true" /><span class="muted small">{{ dueAuto ? 'Filled in from the platform\'s payment term. You can change it.' : 'The deadline to pay the auction house. Set the term in Payables, Payees to have it filled in.' }}</span></label>
        </div>

      </div>

      <div class="card nwcard nwlast" aria-label="Order and amount">
        <h3 class="nwsub">Order and amount</h3>
        <div class="nwgrid">
          <label v-if="kind === 'dealer'" class="f">Order came from<select v-model="form.source"><option value="whatsapp">WhatsApp</option><option value="phone">Phone</option></select></label>
          <template v-if="kind === 'dealer'">
            <label class="f nwwide">Dealer<select v-model="form.dealer_id" @change="pickDealer"><option :value="null">Choose</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ d.name }}</option></select>
              <span class="muted small">Not in the list? <NuxtLink to="/aps?tab=dealers" class="ac">Add the dealer first</NuxtLink></span></label>
            <label class="f">Dealer's highest offer<span class="nwcur"><i>¥</i><NumInput v-model="form.offer_jpy" /></span></label>
            <label class="f">The offer is<select v-model="form.deal_basis"><option value="bid_plus_fixed">Excluding CIF</option><option value="cif">Including CIF</option></select></label>
          </template>
          <label class="f">Salesperson<select v-model="form.salesperson_id"><option v-for="s in staff" :key="s.id" :value="s.id">{{ s.name }}</option></select></label>
        </div>
        <template v-if="kind === 'dealer'">
          <p class="small muted nwdep">Deposit: {{ depositText }}</p>
          <div class="nwcif" aria-label="CIF for this order">
            <div class="small muted">CIF guideline (staff only): <b>{{ guide ? yen(guide.jpy) + (guide.pct != null ? ` (${guide.pct}%)` : '') : 'type the offer first' }}</b></div>
            <label class="f">CIF for this customer<span class="nwcur"><i>¥</i><NumInput v-model="form.cif_jpy" /></span></label>
            <div class="nwact">
              <button v-if="guide && form.cif_jpy !== guide.jpy" type="button" class="btn ghost sm" @click="form.cif_jpy = guide.jpy">Use the guideline</button>
              <span v-if="above != null" class="chip" :class="above < 0 ? 'warn' : 'ok'">{{ above === 0 ? 'same as the guideline' : (above > 0 ? '+' : '') + yen(above) + (above > 0 ? ' above the guideline' : ' under the guideline') }}</span>
            </div>
            <div v-if="dealer && dealer.cif_jpy != null" class="small muted">Confirmed for this dealer: {{ yen(dealer.cif_jpy) }}</div>
            <div v-else-if="form.cif_jpy == null" class="small nwwarn">No CIF confirmed yet. An order cannot be saved without it.</div>
            <label v-if="dealer?.ap_id && form.cif_jpy != null && form.cif_jpy !== numOrNull(dealer.cif_jpy)" class="nwchk"><input v-model="form.keep_cif" type="checkbox" /> Also keep it as this dealer's CIF</label>
          </div>
          <label class="nwchk"><input v-model="form.sees_won_price" type="checkbox" /> The dealer sees the final winning price and pays it</label>
        </template>
        <label class="f">Note (staff only)<textarea v-model="form.note" rows="3" /></label>
      </div>
      <div v-if="formErr" class="err" role="alert">{{ formErr }}</div>
      <div class="nwact nwbar"><button class="btn" :disabled="busy">{{ busy ? 'Saving ...' : 'Save order' }}</button><NuxtLink to="/sales-orders" class="btn ghost">Cancel</NuxtLink></div>
    </form>
  </div>
</template>

<script setup lang="ts">
import { depositJpy, cifGuide } from '@aim/core'
const db = useDb()
const { user, isStaff } = useAuth()
const { yen } = useJp()
const KINDS = [{ key: 'dealer', label: 'Dealer order' }, { key: 'stock', label: 'Company stock' }]
const kind = ref<'dealer' | 'stock'>('dealer')
const loading = ref(true), err = ref(''), busy = ref(false), formErr = ref('')
const guideRows = ref<any[]>([]), staff = ref<any[]>([]), dealers = ref<any[]>([]), dealerErr = ref('')
const form = ref<any>({ lot_id: null, brand: '', model: '', grade: '', model_code: '', mfg_year: '', first_reg_month: null, chassis_no: '', engine_no: '', engine_cc: null, fuel: '', color: '', color_code: '', mileage_km: null, seats: null, plate_shaken: null,
  auction_house: '', platform_id: null, venue_id: null, location: '', lot_no: '', auction_date: '', auction_due: '', bought: '',
  source: 'whatsapp', salesperson_id: null, dealer_id: null, offer_jpy: null, deal_basis: 'bid_plus_fixed', sees_won_price: false, cif_jpy: null, keep_cif: true, note: '' })
const platforms = ref<any[]>([]), platformErr = ref('')
const platform = computed(() => platforms.value.find((p) => p.id === form.value.platform_id) || null)
const auctionText = computed(() => {
  const p = platform.value
  if (!p) return text0(form.value.auction_house)
  const v = p.venues.find((x: any) => x.id === form.value.venue_id)
  return p.venues.length ? (v ? `${p.name} ${v.name}` : p.name) : text0(form.value.location) ? `${p.name} · ${form.value.location.trim()}` : p.name
})
function text0(x: string) { return (x || '').trim() || null }
const byHand = ref(true), lotQ = ref(''), found = ref<any[]>([]), searched = ref(false)
// the deposit follows the dealer's own preset (their percentage); no preset: the invoice default applies
const depPct = computed(() => (dealer.value?.deposit_pct != null ? Number(dealer.value.deposit_pct) : null))
const deposit = computed(() => (depPct.value != null && form.value.offer_jpy ? depositJpy('percent', depPct.value, form.value.offer_jpy) : null))
const depositText = computed(() => (!dealer.value ? 'follows the dealer\'s preset once you choose the dealer' : depPct.value != null ? `${depPct.value}% of the offer (this dealer's preset)${deposit.value != null ? ' = ' + yen(deposit.value) : ''}` : 'this dealer has no preset: the standard deposit applies when the invoice is made'))
const numOrNull = (v: unknown) => (v == null || v === '' ? null : Number(v))
const dealer = computed(() => dealers.value.find((x) => x.id === form.value.dealer_id) || null)
const guide = computed(() => cifGuide(guideRows.value, form.value.offer_jpy || null))
const above = computed(() => (guide.value && form.value.cif_jpy != null ? form.value.cif_jpy - guide.value.jpy : null))
// make, model, grade, model code, chassis and engine number are always capital letters
for (const k of ['brand', 'model', 'grade', 'model_code', 'chassis_no', 'engine_no']) watch(() => form.value[k], (v) => { if (typeof v === 'string' && v !== v.toUpperCase()) form.value[k] = v.toUpperCase() })
// the payment due date follows the platform / venue term from Payables, Payees; a date typed by hand is left alone
const dueTouched = ref(false), dueAuto = ref(false)
watch(() => [form.value.platform_id, form.value.venue_id, form.value.auction_date] as const, async ([pid, vid, ad]) => {
  if (!pid || dueTouched.value) return
  const r = await db.rpc('pay_due', { p_payee: pid, p_venue: vid || null, p_sale: ad || null, p_invoice: null })
  const d = r.error ? null : (r.data as string | null)
  if (dueTouched.value) return
  form.value.auction_due = d || ''; dueAuto.value = !!d
})
let filled: number | null = null
watch(() => [form.value.dealer_id, guide.value?.pct] as const, () => {
  const v = form.value
  const next = guide.value?.pct != null ? null : numOrNull(dealer.value?.cif_jpy)
  if (v.cif_jpy == null || v.cif_jpy === filled) v.cif_jpy = filled = next
})
function setKind(k: 'dealer' | 'stock') { kind.value = k; formErr.value = ''; form.value.source = k === 'stock' ? 'stock' : form.value.source === 'stock' ? 'whatsapp' : form.value.source }
function typeByHand() { byHand.value = true; form.value.lot_id = null }
let timer: ReturnType<typeof setTimeout> | null = null
function searchLots() {
  if (timer) clearTimeout(timer)
  searched.value = false
  timer = setTimeout(async () => {
    const words = lotQ.value.replace(/[^\p{L}\p{N} -]/gu, ' ').trim().split(/\s+/).filter(Boolean).slice(0, 3)
    if (words.join('').length < 2) { found.value = []; return }
    let query = db.from('lots').select('id,brand,model,mfg_year,grade,color,chassis_no,mileage_km,venue,lot_no,auction_date')
    for (const w of words) query = query.or(`brand.ilike.%${w}%,model.ilike.%${w}%,lot_no.ilike.%${w}%`)
    const r = await query.order('auction_date', { ascending: false }).limit(12)
    if (r.error) formErr.value = r.error.message
    found.value = r.data || []; searched.value = true
  }, 350)
}
function useLot(l: any) {
  Object.assign(form.value, { lot_id: l.id, brand: l.brand || '', model: l.model || '', mfg_year: l.mfg_year || '', grade: l.grade || '', color: l.color || '', chassis_no: l.chassis_no || '',
    mileage_km: l.mileage_km ?? null, auction_house: l.venue || '', platform_id: null, venue_id: null, lot_no: l.lot_no != null ? String(l.lot_no) : '', auction_date: l.auction_date || '' })
  // match the picked car's venue (e.g. "USS Tokyo") to a platform and venue
  const ven = String(l.venue || '').toLowerCase()
  const p = platforms.value.find((x) => ven.startsWith(x.name.toLowerCase().split(' ')[0]))
  if (p) { form.value.platform_id = p.id; form.value.venue_id = p.venues.find((x: any) => ven.includes(x.name.toLowerCase()))?.id || null }
  found.value = []; lotQ.value = ''; searched.value = false
}
function pickDealer() {
  const d = dealers.value.find((x) => x.id === form.value.dealer_id)
  form.value.sees_won_price = d?.sees_won_price === true; form.value.keep_cif = d?.cif_jpy == null
}
async function saveCar() {
  const v = form.value
  const d = dealers.value.find((x) => x.id === v.dealer_id)
  const stock = kind.value === 'stock'
  const name = stock ? 'PAW-J stock' : d ? d.name : ''
  const year = String(v.mfg_year || '').trim()
  formErr.value = !v.brand.trim() || !v.model.trim() ? 'Type the make and model'
    : year && !(/^\d{4}$/.test(year) && +year >= 1950 && +year <= 2100) ? 'The year should be 4 digits'
      : !name ? dealerErr.value || 'Choose the dealer'
        : stock ? ''
          : !v.offer_jpy ? 'Type the dealer’s highest offer'
            : v.cif_jpy == null || v.cif_jpy < 0 ? 'Confirm the CIF for this customer' : ''
  if (formErr.value) return
  busy.value = true
  const text = (x: string) => (x || '').trim() || null
  const r = await db.from('car_files').insert({
    source: stock ? 'stock' : v.source, ...(v.bought ? { purchase_type: v.bought } : {}), lot_id: v.lot_id, dealer_id: stock ? null : v.dealer_id, party_name: name, party_phone: stock ? null : d?.phone || null, salesperson_id: v.salesperson_id,
    brand: v.brand.trim(), model: v.model.trim(), mfg_year: year ? +year : null, grade: text(v.grade), color: text(v.color), chassis_no: text(v.chassis_no), mileage_km: v.mileage_km,
    ...(text(v.engine_no) ? { engine_no: text(v.engine_no) } : {}), ...(text(v.model_code) ? { model_code: text(v.model_code) } : {}), ...(v.first_reg_month ? { first_reg_month: v.first_reg_month } : {}), ...(v.engine_cc ? { engine_cc: v.engine_cc } : {}),
    ...(text(v.fuel) ? { fuel: text(v.fuel) } : {}), ...(text(v.color_code) ? { color_code: text(v.color_code) } : {}), ...(v.seats ? { seats: v.seats } : {}), ...(v.plate_shaken ? { plate_shaken: v.plate_shaken } : {}),
    auction_house: auctionText.value, lot_no: text(v.lot_no), auction_date: v.auction_date || null, ...(v.auction_due ? { auction_due: v.auction_due } : {}),
    offer_jpy: stock ? null : v.offer_jpy, deal_basis: stock ? 'bid_plus_fixed' : v.deal_basis, sees_won_price: stock ? false : v.sees_won_price, deposit_jpy: stock ? null : deposit.value, cif_charge_jpy: stock ? null : v.cif_jpy, note: text(v.note),
  }).select('id').single()
  if (r.error) { busy.value = false; formErr.value = r.error.message; return }
  let notKept = ''
  if (!stock && isStaff.value && d?.ap_id && v.keep_cif && v.cif_jpy !== numOrNull(d.cif_jpy)) {
    const k = await db.rpc('dealer_cif_set', { p_ap: d.ap_id, p_cif: v.cif_jpy })
    if (k.error) notKept = k.error.message
  }
  busy.value = false
  if (notKept) { err.value = 'The order is saved, but the dealer’s CIF was not: ' + notKept }
  await navigateTo(`/japan/${(r.data as any).id}`)
}
onMounted(async () => {
  const [c, p, dl, pl] = await Promise.all([db.from('cif_rates').select('from_jpy,to_jpy,mode,value,active').order('from_jpy'), db.rpc('japan_people'), db.rpc('jp_dealers'), db.rpc('pay_payees_list')])
  platformErr.value = pl.error ? (/pay_payees_list|schema cache/.test(pl.error.message) ? 'The platform list is not ready: run the database update 142.' : pl.error.message) : ''
  const byName = (a: any, b: any) => String(a.name).localeCompare(String(b.name), undefined, { sensitivity: 'base' })
  platforms.value = ((pl.data as any[]) || []).filter((x) => x.active && ['auction', 'platform'].includes(x.kind)).map((x) => ({ ...x, venues: (x.venues || []).filter((v: any) => v.active).sort(byName) })).sort(byName)
  guideRows.value = (c as any).data || []
  staff.value = [...((p.data as any)?.staff || [])].sort((a: any, b: any) => String(a.name).localeCompare(String(b.name), undefined, { sensitivity: 'base' }))
  if (user.value && staff.value.some((s) => s.id === user.value!.id)) form.value.salesperson_id = user.value.id
  dealerErr.value = dl.error ? (/jp_dealers|schema cache/.test(dl.error.message) ? 'The dealer list is not ready: run the database update 140.' : dl.error.message) : ''
  dealers.value = (dl.data as any[]) || []
  loading.value = false
})
</script>

<style scoped>
.nwseg { display: inline-flex; flex-wrap: wrap; border: 1px solid var(--line, #333); border-radius: 10px; overflow: hidden; margin: 8px 0 }
.nwseg button { border: 0; border-right: 1px solid var(--line, #333); background: transparent; color: inherit; font: inherit; font-weight: 600; padding: 10px 16px; cursor: pointer }
.nwseg button:last-child { border-right: 0 }
.nwseg button:hover { background: rgba(255, 255, 255, 0.05) }
.nwseg button.on { background: var(--accent, #ff6a33); color: #fff }
.nwnote { margin: 0 0 10px }
.nwsub { font-size: 15px; font-weight: 700; color: #fff; margin: 0 0 8px }
.nwup { text-transform: uppercase }
.nwcard { margin-top: 0 !important; border-radius: 0; border-top-width: 0 } .nwseg + .nwnote + .nwcard, .nwnote + .nwcard { border-top-width: 1px; border-radius: 14px 14px 0 0 } .nwcard.nwlast { border-radius: 0 0 14px 14px }
.nwgrid { margin-top: 12px; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px }
.nwgrid .f { margin-top: 0 } .nwwide { grid-column: 1 / -1 }
.nwfound { display: grid; gap: 4px; max-height: 220px; overflow-y: auto; margin: 6px 0 }
.nwfound button { text-align: left; background: transparent; border: 1px solid var(--line, #333); border-radius: 10px; padding: 8px 10px; cursor: pointer; color: inherit; font: inherit }
.nwcur { position: relative; display: block } .nwcur i { position: absolute; left: 12px; top: 50%; transform: translateY(-50%); font-style: normal; color: var(--mu, #9a9a9a); pointer-events: none } .nwcur :deep(input) { padding-left: 28px }
.nwbar { margin: 16px 0 28px; gap: 12px }
@media (max-width: 640px) { .nwbar .btn { flex: 1 } }
.nwdep { margin: 10px 0 }
.nwcif { display: grid; gap: 8px; border: 1px solid var(--line, #333); border-radius: 10px; padding: 12px; margin: 10px 0 }
.nwwarn { color: var(--warn, #f0b23c) }
.nwchk { display: flex; align-items: center; gap: 8px; font-size: 13px; margin: 8px 0 } .nwchk input { width: auto; height: auto }
.nwact { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; margin: 12px 0 }
@media (max-width: 640px) { .nwgrid { grid-template-columns: 1fr } }
</style>
