<template>
  <div>
    <a href="/cars" class="backlink" @click.prevent="back"><RailIcon name="back" />All cars</a>
    <div v-if="err" class="err" style="margin-top: 10px">{{ err }}</div>
    <div v-if="loading" class="muted" style="margin-top: 14px">Loading ...</div>
    <div v-else-if="!car" class="card muted" style="margin-top: 14px">This car is no longer available.</div>

    <div v-else class="grid two" style="margin-top: 10px">
      <div>
        <div class="card" style="padding: 10px">
          <div class="hero"><img v-if="photos[pi]" :src="photos[pi]" alt="" /><span v-else class="muted">no photo</span></div>
          <div v-if="photos.length > 1" class="thumbs"><img v-for="(p, i) in photos" :key="p" :src="p" :class="{ on: i === pi }" loading="lazy" alt="" @click="pi = i" /></div>
        </div>
        <div v-if="car.sheet_url" class="card" style="margin-top: 14px">
          <h2>Auction sheet</h2>
          <a :href="car.sheet_url" target="_blank" rel="noopener"><img :src="car.sheet_url" class="sheet" loading="lazy" alt="Auction sheet" /></a>
        </div>
        <PosterCard v-if="isStaff" :car="car" :est="estTop" style="margin-top: 14px; display: block" />
      </div>

      <div class="grid" style="align-content: start">
        <div v-if="car.needs_review" class="card review">
          <b>Check the auction sheet</b>
          <div class="small">Some details of this car could not be read clearly from the sheet and may be wrong<template v-if="car.review_note"> ({{ car.review_note }})</template>. Please check the sheet before you bid.</div>
        </div>
        <div class="card">
          <div class="muted small">{{ car.venue }}<template v-if="isStaff"> · <b title="Where this car was found (staff only)">{{ car.source === 'asnet' ? 'ASNET' : 'USS' }}</b></template> · lot {{ car.lot_no }} · {{ car.auction_date }} · {{ closingTimeText(car.bid_deadline) }}</div>
          <h1 style="margin-top: 4px">{{ car.brand }} {{ car.model }}</h1>
          <div class="row wrap" style="gap: 10px; justify-content: space-between; align-items: center">
            <div v-if="estTop != null">
              <div class="muted small" title="Estimated import price at the suggested bid (what cars like this usually sell for)">Est. import price</div>
              <div class="price" style="margin-top: 0">RM {{ Math.round(estTop).toLocaleString('en-US') }}</div>
              <div class="sp2">Start price <span>{{ money(car.start_price_jpy) }}</span></div>
            </div>
            <div v-else><div class="muted small">Start price</div><div class="price" style="margin-top: 0">{{ money(car.start_price_jpy) }}</div></div>
            <div class="cur" role="group" aria-label="Currency"><button :class="{ on: cur === 'RM' }" @click="setCur('RM')">RM</button><button :class="{ on: cur === 'JPY' }" @click="setCur('JPY')">¥</button></div>
          </div>
          <div v-if="car.start_price_jpy > 0" class="muted small">{{ yen(car.start_price_jpy) }} at ¥1 = RM {{ rate }}. The final price is set at the auction.</div>
          <div class="row wrap" style="gap: 8px; margin-top: 10px; justify-content: flex-start"><button v-if="!isStaff" class="btn ghost sm fav" :class="{ starred: watching }" @click="star"><RailIcon name="heart" :filled="watching" />{{ watching ? 'In your favourites' : 'Add to favourites' }}</button></div>
          <div class="row wrap" style="gap: 6px; margin-top: 10px"><span class="chip" :class="chipCls(car.bid_deadline)">{{ closes(car.bid_deadline) }}</span><span v-if="!isPlaceholderDeadline(car.bid_deadline)" class="chip">{{ fmtMyt(car.bid_deadline) }} MYT</span></div>
        </div>

        <div v-if="recBid" class="card">
          <h2>{{ pick === 'low' ? 'Lowest same-trim sale' : pick === 'high' ? 'Highest same-trim sale' : 'Suggested bid' }} <span v-if="recBid.few" class="chip warn" title="Only 1 or 2 past sales match this car">Few sales</span></h2>
          <BidPeriods v-if="periods" :periods="periods" :months="recBid.months" @choose="choosePeriod" />
          <div v-if="recBid.low_jpy != null && recBid.sales > 1" class="pickrow" role="group" aria-label="Which price">
            <button v-for="o in PICKS" :key="o.k" type="button" :class="{ on: pick === o.k }" :aria-pressed="pick === o.k" @click="pick = o.k">{{ o.label }}</button>
          </div>
          <div class="price">{{ cur === 'JPY' ? yen(recJpy!) : rm(recJpy!) }}</div>
          <div class="muted small" style="margin-bottom: 4px">{{ cur === 'JPY' ? rm(recJpy!) : yen(recJpy!) }}</div>
          <div class="muted small">{{ pick === 'low' ? 'The lowest price among the sales behind the recommendation' : pick === 'high' ? 'The highest price among the sales behind the recommendation' : 'What cars like this sold for, on average, rounded up to the next ¥5,000' }}: {{ recBid.basis }}. A guide, not a promise: check the sheet for changes made to a car, which past sales do not record.</div>
          <PriceSales v-if="isStaff" :car="car" :rec="recBid" />
          <button v-if="!isStaff && (!open || open.status === 'pending')" class="btn ghost sm" style="margin-top: 8px" @click="useSuggested">Use it as my bid</button>
        </div>
        <div v-else-if="recNone" class="card">
          <h2>Suggested bid</h2>
          <div><b>No comparable sales</b></div>
          <div class="muted small">No past sale has the same model and trim, chassis code and auction score within 1 year of this car, so no price is suggested.</div>
        </div>

        <div v-if="costDone" class="card">
          <h2>Import price breakdown</h2>
          <div v-if="!bd || selfCalc">
            <ImportCalc :car="car" :price-jpy="recJpy || (car.start_price_jpy > 0 ? car.start_price_jpy : 0)" :docket-id="docket?.id || null" :price-note="recBid ? PICK_NOTE[pick] : '(the starting price; change it to try another price)'" />
            <button v-if="selfCalc" class="btn ghost sm" style="margin-top: 8px" @click="selfCalc = false">Back to the standard breakdown</button>
          </div>
          <template v-else>
            <label class="fld">Car price ({{ unit }})<NumInput v-model="bodyInput" /></label>
            <div class="muted small">{{ priceBasis }}</div>
            <div class="ratebar">
              <label class="muted small" for="rateIn">Exchange rate ¥1 = RM</label>
              <NumInput id="rateIn" v-model="rateIn" decimal class="fee rateinp" aria-label="Exchange rate, RM for ¥1" />
              <button class="btn ghost sm" title="Round the rate up to 3 decimals, e.g. 0.026465 becomes 0.027" @click="roundRate">Round up</button>
              <button v-if="customRate" class="btn ghost sm" @click="customRate = null">Back to {{ rate }}</button>
            </div>
            <table v-if="pricing.importMyr != null" class="spec">
              <tr><td>Car price<span v-if="pricing.bodyJpy != null" class="yn">¥{{ Math.round(pricing.bodyJpy).toLocaleString('en-US') }}</span></td><td class="r feecell"><span>{{ sym }}</span><span class="amt">{{ amt(pricing.bodyMyr) }}</span></td></tr>
              <tr><td>CIF<span v-if="pricing.agentJpy != null" class="yn">¥{{ Math.round(pricing.agentJpy).toLocaleString('en-US') }}</span></td><td class="r feecell"><span>{{ sym }}</span><span class="amt">{{ amt(pricing.agentMyr) }}</span></td></tr>
              <tr><td>Customs duty</td><td class="r feecell"><span>{{ sym }}</span><span class="amt">{{ amt(dutyMyr) }}</span></td></tr>
              <tr><td>Port clearance</td><td class="r feecell"><span>RM</span><NumInput v-model="portIn" class="fee" aria-label="Port clearance in RM" /></td></tr>
              <tr><td>Carrier fee</td><td class="r feecell"><span>RM</span><NumInput v-model="inlandIn" class="fee" aria-label="Carrier fee in RM" /></td></tr>
              <tr><td>AP fee</td><td class="r feecell"><span>RM</span><NumInput v-model="apFeeIn" class="fee" aria-label="AP fee in RM" /></td></tr>
              <tr class="sum"><td><b>Import price</b></td><td class="r feecell"><span>{{ sym }}</span><b class="amt">{{ amt(pricing.importMyr) }}</b></td></tr>
            </table>
            <div class="feebar">
              <span class="muted small">Port, carrier fee and AP fee are yours to change: the import price recounts as you type.</span>
              <span class="feeacts">
                <button v-if="feesChanged" class="btn ghost sm" @click="resetFees">Reset</button>
                <button v-if="!isStaff && feesChanged" class="btn sm" :disabled="feeBusy" @click="saveFees">Save as my default</button>
              </span>
            </div>
            <div v-if="feeMsg" :class="feeOk ? 'okmsg' : 'err'" style="margin-top: 6px">{{ feeMsg }}</div>
            <div v-if="docket" class="dk">
              <div class="muted small">Docket used (Customs price guide)</div>
              <button v-if="!isStaff" class="btn ghost sm" style="float: right" @click="selfCalc = true">Try another docket</button>
              <div><b>{{ docket.model }}</b> <span class="muted small">{{ docket.cc ? docket.cc + ' cc' : '' }} · edition {{ docket.year }}</span></div>
              <div v-if="dline?.jpy != null" class="muted small">Customs value ¥{{ dline.jpy.toLocaleString('en-US') }} for this age of car</div>
            </div>
            <p class="muted small" style="margin-top: 8px">An estimate at ¥1 = RM {{ rateUsed }}. It does not include your own prep or margin.</p>
          </template>
        </div>

        <div v-if="isStaff" class="card muted small">Bid orders from dealers are placed and tracked in the <NuxtLink to="/bids">Bid queue</NuxtLink>.</div>
        <div v-else class="card">
          <h2>Your bid order</h2>
          <div v-if="open" class="okmsg" style="margin: 10px 0">
            You have an order of <b>{{ rm(open.max_bid_jpy) }}</b> ({{ yen(open.max_bid_jpy) }}) —
            {{ open.status === 'placed' ? 'placed by our team, it can no longer be changed.' : 'waiting for our team. You can change or cancel it until it is placed.' }}
          </div>
          <template v-if="!open || open.status === 'pending'">
            <label class="fld">Your highest bid ({{ unit }})
              <NumInput v-model="bidInput" :placeholder="'e.g. ' + examples" />
            </label>
            <div class="muted small" style="margin: 6px 0 10px">
              <template v-if="bidJpy > 0">We bid in yen steps of ¥5,000: your order will be <b>{{ yen(bidJpy) }}</b> (about {{ rm(bidJpy) }}). It is the most we will bid; the car is bought for the lowest price that wins.</template>
              <template v-else>Type the most you want to pay, in {{ unit }}.</template>
            </div>
            <textarea v-model="note" rows="2" placeholder="Note for our team (optional)" style="width: 100%"></textarea>
            <MoneyWarning v-model:ok="mwOk" order />
            <div v-if="msg" :class="msgOk ? 'okmsg' : 'err'" style="margin-top: 10px">{{ msg }}</div>
            <div class="row wrap" style="gap: 8px; margin-top: 12px">
              <button class="btn" :disabled="busy || bidJpy <= 0 || closed || !mwOk" @click="submit">{{ open ? 'Update order' : 'Place bid order' }}</button>
              <button v-if="open" class="btn danger" :disabled="busy" @click="cancel">Cancel order</button>
            </div>
          </template>
          <div v-if="closed" class="err" style="margin-top: 10px">The bid deadline for this car has passed.</div>
        </div>

        <div class="card">
          <h2>Details</h2>
          <table class="spec">
            <tr v-for="r in specs" :key="r[0]"><td>{{ r[0] }}</td><td>{{ r[1] }}</td></tr>
          </table>
          <div v-if="car.equipment" style="margin-top: 12px"><div class="muted small">Equipment</div><div>{{ car.equipment }}</div></div>
          <div v-if="car.notes" style="margin-top: 12px"><div class="muted small">Seller notes</div><div>{{ car.notes }}</div></div>
          <div v-if="car.inspector_report" style="margin-top: 12px"><div class="muted small">Inspector report</div><div>{{ car.inspector_report }}</div></div>
          <SheetNames :info="car.sheet_info" />
        </div>

        <div v-if="features.length && hasFeature('feature_search')" class="card">
          <h2>On this car</h2>
          <div class="row wrap" style="gap: 6px; margin-top: 8px; justify-content: flex-start">
            <span v-for="f in features" :key="f.key" class="chip" :title="f.evidence || ''">{{ f.label }}</span>
          </div>
        </div>
        <LockedCard v-else-if="!isStaff && !hasFeature('feature_search')" feature="feature_search" />
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { watch as vueWatch } from 'vue'
import { fmtMyt, offerPricing, calcDuty, type DutyRate, docketLine, BID_STEP, type Docket, closesInfo, closingTimeText, isPlaceholderDeadline } from '@aim/core'

const db = useDb()
const route = useRoute()
const now = useNow()
const router = useRouter()
const { rate, loadRate, rm, yen, rmToBidJpy, left, cur, loadCur, setCur, money } = useLite()
const { isStaff, hasFeature } = useAuth()
const mwOk = ref(false)                       // the dealer's tick(s) above the order button
/** Back to the list as it was (filters and all); a car opened from a link goes to the plain list. */
function back() { if (import.meta.client && (window.history.state as any)?.back) router.back(); else navigateTo('/cars') }
const watch = useWatch()
const watching = computed(() => !!car.value && watch.has(car.value.id))
async function star() { try { await watch.toggle(car.value.id) } catch (e: any) { err.value = e.message } }
// suggested bid and import price breakdown
const recBid = ref<{ price_jpy: number; low_jpy?: number; high_jpy?: number; sales: number; months?: number; basis: string; few?: boolean } | null>(null), recNone = ref(false)
// the same price worked out over the last 1, 2, 3 and 4 months; choosing one makes it the price of the page
const periods = ref<Record<string, any> | null>(null)
function choosePeriod(n: number) { if (periods.value?.[n]) recBid.value = periods.value[n] }
/** The recommendation of one car. Before migration 67 there are no periods: the one recommendation, as before. */
async function bidFor(id: string): Promise<{ data: any; error: any }> {
  const p = await db.rpc('recommended_bid_periods', { p_lot_id: id })
  if (!p.error && p.data) { periods.value = p.data.periods; return { data: p.data.auto, error: null } }
  return await db.rpc('recommended_bid', { p_lot_id: id })
}
const bd = ref<any>(null), costDone = ref(false)
// the price shown can be the recommended one (the average) or the lowest / highest of the very same sales: everything on the page follows
type Pick = 'low' | 'avg' | 'high'
const pick = ref<Pick>('avg')
const PICKS: { k: Pick; label: string }[] = [{ k: 'low', label: 'Lowest' }, { k: 'avg', label: 'Recommended' }, { k: 'high', label: 'Highest' }]
const recJpy = computed<number | null>(() => (!recBid.value ? null : (pick.value === 'low' ? recBid.value.low_jpy : pick.value === 'high' ? recBid.value.high_jpy : null) ?? recBid.value.price_jpy))
const PICK_NOTE: Record<Pick, string> = { avg: '(the suggested bid; change it to try another price)', low: '(the lowest same-trim sale; change it to try another price)', high: '(the highest same-trim sale; change it to try another price)' }
const features = ref<any[]>([])
const selfCalc = ref(false)
const bodyJpy = ref(0), priceBasis = ref('')      // the car price is kept in YEN, so switching RM / ¥ never changes it
const customRate = ref<number | null>(null)      // a rate typed in the breakdown (e.g. the rate you really pay); empty = the live rate
const rateUsed = computed(() => (customRate.value && customRate.value > 0 ? customRate.value : rate.value))
const rateIn = computed<number | null>({ get: () => rateUsed.value || null, set: (v) => { customRate.value = v && v > 0 && v !== rate.value ? v : null } })
const roundRate = () => { rateIn.value = Math.ceil(rateUsed.value * 1000 - 1e-9) / 1000 }      // 0.026465 -> 0.027
const bodyInput = computed<number | null>({
  get: () => (bodyJpy.value > 0 ? (cur.value === 'JPY' ? Math.round(bodyJpy.value) : Math.round(bodyJpy.value * rateUsed.value)) : null),
  set: (v) => { bodyJpy.value = !v ? 0 : cur.value === 'JPY' ? v : rateUsed.value > 0 ? v / rateUsed.value : 0 },
})
// Customs duty with a typed rate: the docket (yen) is converted at the rate, loaded and added to the standard fare, so the duty is NOT in proportion to the rate.
// The customs value is worked out at the live rate and at the typed rate with the same rules as the calculator; the duty (customs value x the car's own multiplier) follows it.
const dutyRef = ref<{ rates: DutyRate[]; currencies: any[] } | null>(null)
vueWatch(customRate, async (v) => {
  if (!v || dutyRef.value) return
  try { const { data } = await db.rpc('car_duty_reference'); if (data) dutyRef.value = { rates: (data.rates || []).map((r: any) => ({ ...r, multiplier: Number(r.multiplier) })), currencies: data.currencies || [] } } catch { /* the duty then stays at the live rate */ }
})
const dutyMyr = computed(() => {
  if (!bd.value) return null
  const base = Number(bd.value.duty_myr), d = docket.value, c = car.value, ref = dutyRef.value
  if (!customRate.value || !(rate.value > 0) || !d || !c || !ref || (d.currency_code && d.currency_code !== 'JPY')) return base
  // the registration date that gives the same age the saved duty was worked out with (the sheet's month is sometimes unreadable, the age is always saved)
  const age = bd.value.age_months, t = new Date().getFullYear() * 12 + new Date().getMonth() - Number(age)
  const year = age != null ? Math.floor(t / 12) : c.first_reg_year || c.mfg_year, month = age != null ? (t % 12) + 1 : c.mfg_month || c.first_reg_month
  if (!year || !month) return base
  const standardFare = ref.currencies.find((x: any) => x.code === (d.currency_code || 'JPY'))?.standard_fare_myr ?? undefined
  const at = (r: number, vehicleType: 'car' | 'non_car') => calcDuty({ docket: d, mfgYear: year, mfgMonth: month, rate: r, rates: ref.rates, standardFare, vehicleType, cc: d.cc ? undefined : c.engine_cc || undefined }).dutyMyr
  // the saved duty was worked out for this car's own vehicle type (Saloon or Not): take the type whose duty at the live rate is closest to it, then work the duty out afresh at the typed rate
  const types = (['car', 'non_car'] as const).map((t) => ({ live: at(rate.value, t), typed: at(customRate.value!, t) })).filter((x) => x.live != null && x.typed != null)
  if (!types.length) return base
  return types.sort((a, b) => Math.abs(a.live! - base) - Math.abs(b.live! - base))[0]!.typed
})
const money2 = (jpy: number) => (cur.value === 'JPY' ? yen(jpy) : rm(jpy) + ' · ' + yen(jpy))
const rmf = (n: number | null | undefined) => fmtMoney(n)
const num = (v: unknown) => (v === null || v === undefined ? null : Number(v))
const docket = computed<Docket | null>(() => (bd.value?.docket ? { ...bd.value.docket, amt_12m_24m: num(bd.value.docket.amt_12m_24m), amt_24m_36m: num(bd.value.docket.amt_24m_36m), amt_36m_48m: num(bd.value.docket.amt_36m_48m), amt_48m_60m: num(bd.value.docket.amt_48m_60m), amt_60m_plus: num(bd.value.docket.amt_60m_plus) } : null))
const dline = computed(() => (docket.value && car.value ? docketLine(docket.value, car.value.mfg_year, car.value.mfg_month || car.value.first_reg_month) : null))
const sym = 'RM'      // the breakdown is always in RM: the RM / ¥ switch at the top only changes the Car price box
const amt = (n: number | null | undefined) => (n == null ? '–' : Math.round(n).toLocaleString('en-US'))      // the number alone: the RM sits in its own column so every line lines up
// port clearance, carrier fee and AP fee (RM): start from the AP holder's own default (or the team's), can be changed here and saved
const portIn = ref<number | null>(0), inlandIn = ref<number | null>(0), apFeeIn = ref<number | null>(0)
const feeBusy = ref(false), feeMsg = ref(''), feeOk = ref(false)
const feesChanged = computed(() => !!bd.value && (Number(portIn.value || 0) !== Number(bd.value.port_myr) || Number(inlandIn.value || 0) !== Number(bd.value.inland_myr) || Number(apFeeIn.value || 0) !== Number(bd.value.ap_fee_myr)))
function resetFees() { portIn.value = Number(bd.value.port_myr); inlandIn.value = Number(bd.value.inland_myr); apFeeIn.value = Number(bd.value.ap_fee_myr); feeMsg.value = '' }
async function saveFees() {
  feeBusy.value = true; feeMsg.value = ''
  const { error } = await db.rpc('save_my_import_fees', { p_port: Number(portIn.value || 0), p_inland: Number(inlandIn.value || 0), p_ap_fee: Number(apFeeIn.value || 0) })
  feeOk.value = !error; feeMsg.value = error ? error.message : 'Saved. These are now your starting figures on every car and in the calculator.'
  if (!error) bd.value = { ...bd.value, port_myr: Number(portIn.value || 0), inland_myr: Number(inlandIn.value || 0), ap_fee_myr: Number(apFeeIn.value || 0) }
  feeBusy.value = false
}
// the estimate at the top: the import price at the SUGGESTED bid (the same figure as on the cars page), with the fees and rate shown below
const estTop = computed(() => {
  if (!bd.value || !recBid.value) return null
  return offerPricing({ historyJpy: recJpy.value!, rate: rateUsed.value, dutyMyr: dutyMyr.value, portMyr: Number(portIn.value || 0), inlandMyr: Number(inlandIn.value || 0), apFeeMyr: Number(apFeeIn.value || 0) }).importMyr
})
const pricing = computed(() => offerPricing({ historyJpy: bodyJpy.value > 0 ? Math.round(bodyJpy.value) : null, rate: rateUsed.value, dutyMyr: dutyMyr.value, portMyr: Number(portIn.value || 0), inlandMyr: Number(inlandIn.value || 0), apFeeMyr: Number(apFeeIn.value || 0) }))
function useSuggested() { if (recJpy.value) bidInput.value = fromJpy(recJpy.value) }
// a choice made goes into the car price of the breakdown
vueWatch([recJpy, pick], () => { if (recJpy.value) { bodyJpy.value = recJpy.value; priceBasis.value = PICK_NOTE[pick.value] } })
// switching RM / yen converts what is already typed, so the same bid and price stay the same
vueWatch(cur, (now, was) => {
  const toJpy = (v: number) => (was === 'JPY' ? v : rate.value > 0 ? v / rate.value : 0)
  const conv = (v: number | null, step: number) => { if (!v) return v; const jpy = toJpy(v); return now === 'JPY' ? Math.round(jpy / step) * step : Math.round((jpy * rate.value) / 1000) * 1000 }
  bidInput.value = conv(bidInput.value, BID_STEP)
})
async function loadCost(lot: any) {
  const [r, b] = await Promise.all([bidFor(lot.id), db.rpc('ap_lot_breakdown', { p_lot_id: lot.id })])
  if (!r.error) { if (r.data) recBid.value = r.data; else recNone.value = true }
  if (!b.error && b.data) {
    bd.value = b.data
    const lf = (await db.rpc('import_fees_lite')).data      // lite has its own shared defaults (0 until staff set them); the dealer's own saved figures still win
    if (lf) bd.value = { ...bd.value, port_myr: lf.effective.port_myr, inland_myr: lf.effective.inland_myr, ap_fee_myr: lf.effective.ap_fee_myr }
    resetFees()
  }
  costDone.value = true
  const base = recJpy.value || (lot.start_price_jpy > 0 ? lot.start_price_jpy : 0)
  bodyJpy.value = base || 0
  priceBasis.value = recBid.value ? PICK_NOTE[pick.value] : lot.start_price_jpy > 0 ? '(the starting price; change it to try another price)' : '(type the price you expect)'
}
const car = ref<any>(null), open = ref<any>(null), loading = ref(true), err = ref(''), pi = ref(0)
const bidInput = ref<number | null>(null), note = ref(''), busy = ref(false), msg = ref(''), msgOk = ref(false)

const photos = computed<string[]>(() => (Array.isArray(car.value?.photos) ? car.value.photos : []))
const closed = computed(() => !car.value || new Date(car.value.bid_deadline).getTime() <= now.value)
const soon = computed(() => !!car.value && !isPlaceholderDeadline(car.value.bid_deadline) && new Date(car.value.bid_deadline).getTime() - now.value < 6 * 3600_000)
const closes = (iso: string) => closesInfo(iso, now.value).text
const chipCls = (iso: string) => { const c = closesInfo(iso, now.value).cls; return c === 'late' || c === 'soon' ? 'warn' : c === 'unknown' || c === 'closed' ? '' : 'ac' }
const unit = computed(() => (cur.value === 'JPY' ? '¥' : 'RM'))
// the bid and the car price are typed in the chosen currency; the order itself is always in yen steps of 5,000
const bidJpy = computed(() => (cur.value === 'JPY' ? Math.floor((Number(bidInput.value) || 0) / BID_STEP) * BID_STEP : rmToBidJpy(Number(bidInput.value) || 0)))
const fromJpy = (jpy: number) => (cur.value === 'JPY' ? Math.round(jpy) : Math.round((jpy * rate.value) / 1000) * 1000)
const examples = computed(() => (fromJpy(car.value?.start_price_jpy || 0)).toLocaleString('en-US'))
// the money lines of the breakdown, in the chosen currency
const fmtMoney = (myr: number | null | undefined) => (myr == null ? '–' : cur.value === 'JPY' ? '¥' + Math.round(rate.value > 0 ? myr / rate.value : 0).toLocaleString('en-US') : 'RM ' + Math.round(myr).toLocaleString('en-US'))
const specs = computed(() => {
  const c = car.value
  if (!c) return []
  const cc = c.engine_cc ? c.engine_cc.toLocaleString('en-US') + ' cc' : null
  return ([
    ['Year', c.mfg_year ? c.mfg_year + (c.mfg_month ? '/' + String(c.mfg_month).padStart(2, '0') : '') : null], ['Mileage', c.mileage_km != null ? c.mileage_km.toLocaleString('en-US') + ' km' : null],
    ['Auction grade', c.grade], ['Interior grade', c.interior_grade], ['Engine', cc], ['Transmission', c.transmission], ['Fuel', c.fuel], ['Drive', c.drive], ['Steering', c.steering === 'LHD' ? 'Left-hand drive' : c.steering === 'RHD' ? 'Right-hand drive' : '—'], ['Colour', c.color], ['Interior colour', c.interior_color && c.interior_color !== 'Unknown' ? c.interior_color : null], ['Chassis code', c.model_code],
  ] as [string, string | null][]).filter((r) => r[1])
})

async function loadOpen() {
  const { data } = await db.from('bids').select('id,max_bid_jpy,status').eq('lot_id', route.params.id as string).in('status', ['pending', 'placed']).maybeSingle()
  open.value = data || null
}
async function submit() {
  msg.value = ''; busy.value = true
  try {
    const { error } = await db.rpc('place_bid', { p_lot: car.value.id, p_max: bidJpy.value, p_note: note.value.trim() || null })
    if (error) throw error
    await loadOpen(); msgOk.value = true; msg.value = 'Your bid order is saved. Our team will place it at the auction.'
  } catch (e: any) { msgOk.value = false; msg.value = e.message } finally { busy.value = false }
}
async function cancel() {
  if (!open.value || !(await askYes('Cancel this bid order?', { title: 'Cancel bid order', ok: 'Cancel the order', cancel: 'Keep it', danger: true }))) return
  busy.value = true; msg.value = ''
  try { const { error } = await db.rpc('cancel_bid', { p_bid: open.value.id }); if (error) throw error; open.value = null; bidInput.value = null; msgOk.value = true; msg.value = 'Order cancelled.' }
  catch (e: any) { msgOk.value = false; msg.value = e.message } finally { busy.value = false }
}

const viewed = useViewed()
onMounted(() => viewed.mark(route.params.id as string))      // the cars page then shows a Viewed badge on this car
onMounted(async () => {
  try {
    loadCur(); watch.load().catch(() => {})
    await loadRate()
    const { data, error } = await db.from('lots').select('*').eq('id', route.params.id as string).eq('my_eligible', true).maybeSingle()
    if (error) throw error
    car.value = data
    if (data) db.from('lot_paid').select('interior_color').eq('lot_id', data.id).maybeSingle().then((r: any) => { if (r.data?.interior_color && car.value?.id === data.id) car.value = { ...car.value, interior_color: r.data.interior_color } })
    if (data) loadCost(data).catch(() => { costDone.value = true })
    if (data) { const f = await db.from('lot_features').select('key,label,source,evidence').eq('lot_id', data.id); features.value = f.data || [] }
    if (data) { await loadOpen(); if (open.value) bidInput.value = fromJpy(open.value.max_bid_jpy) }
  } catch (e: any) { err.value = e.message } finally { loading.value = false }
})
</script>

<style scoped>
.review { border-color: var(--warn); background: var(--warnbg); color: var(--warn); } .review .small { margin-top: 4px; }
.two { grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr); align-items: start; }
.two > *, .two .grid { min-width: 0; }      /* a big photo or a long word must never make the page wider than the screen */
.hero img, .sheet, .thumbs { max-width: 100%; }
.card { overflow-wrap: anywhere; }
.hero { aspect-ratio: 4 / 3; background: #e9edf3; border-radius: 10px; overflow: hidden; display: grid; place-items: center; }
.hero img { width: 100%; height: 100%; object-fit: contain; background: #0f1115; }
.thumbs { display: flex; gap: 6px; overflow-x: auto; margin-top: 8px; padding-bottom: 2px; }
.thumbs img { width: 72px; height: 54px; object-fit: cover; border-radius: 8px; border: 2px solid transparent; cursor: pointer; flex: none; }
.thumbs img.on { border-color: var(--ac); }
.backlink { display: inline-flex; align-items: center; gap: 2px; font-size: 14px; font-weight: 600; padding: 4px 10px 4px 2px; border-radius: 8px; color: var(--ac); } .backlink:hover { background: var(--acbg); } .backlink svg { width: 22px; height: 22px; }
.starred { color: #ff5a6e; border-color: #ff5a6e; }
.fav { gap: 6px; } .fav svg { width: 16px; height: 16px; }
.cur { display: inline-flex; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
.cur button { background: transparent; border: 0; color: inherit; padding: 6px 14px; cursor: pointer; font-weight: 600; }
.cur button.on { background: var(--ac); color: #fff; }
.r { text-align: right; } .sum td { border-top: 2px solid var(--line); color: inherit !important; }
.dk { margin-top: 14px; padding-top: 10px; border-top: 1px solid var(--line); }
.sheet { width: 100%; border-radius: 8px; margin-top: 10px; }
.price { font-size: 28px; font-weight: 800; margin-top: 4px; }
.sp2 { font-size: 13px; color: var(--mu); margin-top: 2px; } .sp2 span { color: var(--tx); font-weight: 500; }
.fld { display: grid; gap: 5px; color: var(--mu); font-size: 13px; margin-top: 10px; } .fld input { width: 100%; }
.amt { display: inline-block; width: 110px; text-align: right; padding-right: 9px; box-sizing: border-box; } .feecell { white-space: nowrap; } .feecell span { color: var(--mu); margin-right: 6px; } .ratebar { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin: 8px 0 4px; } .rateinp { width: 120px; }
.yn { margin-left: 8px; font-size: 12.5px; color: var(--mu2); } .feecell .amt { color: var(--tx); margin-right: 0; }
.fee { width: 110px; height: 34px; text-align: right; padding: 0 8px; border: 1px solid var(--line); border-radius: 8px; background: #fff; font: inherit; }
.feebar { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap; margin-top: 8px; } .feeacts { display: inline-flex; gap: 8px; }
.spec { width: 100%; border-collapse: collapse; margin-top: 8px; } .spec td { padding: 6px 0; border-bottom: 1px solid var(--line); } .spec td:first-child { color: var(--mu); width: 42%; }
@media (max-width: 860px) { .two { grid-template-columns: minmax(0, 1fr); } }
.pickrow { display: flex; margin: 10px 0 8px; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; } .pickrow button { flex: 1; background: transparent; border: 0; color: inherit; padding: 7px 6px; cursor: pointer; font-weight: 600; font-size: 13px; } .pickrow button + button { border-left: 1px solid var(--line); } .pickrow button.on { background: var(--ac); color: #fff; }
</style>
