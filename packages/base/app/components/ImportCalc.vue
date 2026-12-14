<template>
  <!-- cards: the docket and the breakdown as two cards of their own (the car pages); else one block inside the caller's card -->
  <div :class="{ 'ic-cards': cards }">
    <div v-if="err" class="muted small" :class="{ card: cards }">{{ err }}</div>
    <div v-else-if="!ref_" class="muted small" :class="{ card: cards }">Loading the customs list ...</div>
    <template v-else>
      <div :class="{ card: cards, dk: !cards }">
        <h2 v-if="cards">Customs docket</h2>
        <div v-else class="muted small">Customs docket (Customs price guide)</div>
        <div v-if="docket && !picking" class="picked">
          <div><b>{{ docket.model }}</b> <span class="muted small">{{ docket.cc ? docket.cc + ' cc' : '' }} · edition {{ docket.year }}</span>
            <div v-if="line?.jpy != null" class="muted small">Customs value ¥{{ line.jpy.toLocaleString('en-US') }} for this age of car</div></div>
          <button class="btn ghost sm" type="button" @click="picking = true">Change</button>
        </div>
        <div v-if="saved" class="okmsg" style="margin-top: 8px">{{ saved }}</div>
        <div v-if="saveErr" class="err" style="margin-top: 8px">{{ saveErr }}</div>
        <template v-else>
          <input v-model="search" placeholder="Search the docket (name or code)" style="width: 100%; margin-top: 6px" />
          <div class="list">
            <button v-for="d in candidates" :key="d.id" type="button" class="opt" @click="choose(d)"><b>{{ d.model }}</b><span class="muted small">{{ d.cc ? d.cc + ' cc' : '' }}</span></button>
            <p v-if="!candidates.length" class="muted small">No docket found. Try fewer words.</p>
          </div>
          <button v-if="docket" class="btn ghost sm" type="button" @click="picking = false">Keep {{ docket.model }}</button>
        </template>

        <div class="vt">
          <span class="muted small">Vehicle type (sets the duty rate)</span>
          <select v-if="isStaff" v-model="vtype" :disabled="vtBusy" @change="saveType"><option value="car">Saloon (sedan, hatchback, coupe)</option><option value="non_car">Non-saloon (MPV, SUV, pick-up, van)</option></select>
          <b v-else class="small">{{ vtype === 'non_car' ? 'Non-saloon (MPV, SUV, pick-up, van)' : 'Saloon (sedan, hatchback, coupe)' }}</b>
          <span v-if="vtNote" class="muted small">{{ vtNote }}</span>
        </div>

        <label v-if="!knownMonth" class="f">Month first registered (not filled in yet: check the sheet)
          <select v-model.number="monthPick" @change="offerSave"><option :value="0">Choose the month</option><option v-for="m in 12" :key="m" :value="m">{{ m }}</option></select>
        </label>
        <div v-for="w in duty?.warnings || []" :key="w" class="warnbox" style="margin-top: 8px">{{ w }}</div>
      </div>

      <div :class="{ card: cards }">
        <h2 v-if="cards">Import price breakdown</h2>
        <ImportBreakdown v-model:car-jpy="price" v-model:cif="cifIn" v-model:far="farJpy" v-model:port="port" v-model:inland="inland" v-model:ap-fee="apFee"
          :car-myr="pricing.bodyMyr" :car-note="priceNote?.replace(/^\(|\)$/g, '')" :car-locked="lockPrice"
          :cif-standard="standardCif" :cif-car-fee="carFee" :cif-myr="pricing.agentMyr" :cif-included="cifIncluded"
          :far-myr="farMyr" :duty-myr="duty?.dutyMyr ?? null" :duty-note="duty?.multiplier ? Math.round(duty.multiplier * 10000) / 100 + '%' : ''"
          :inland-name="L.inland" :total="total" />
        <div v-if="total == null" class="muted small" style="margin-top: 10px">{{ !docket ? 'Choose a docket to see the duty and the import price.' : !price ? 'Type the car price.' : !regMonth ? 'Choose the month first registered.' : 'The duty could not be worked out for this docket.' }}</div>
        <div class="ratebar">
          <span class="inbox wide grow"><span class="sy">Exchange rate ¥1 = RM</span><NumInput v-model="rateIn" decimal class="fee rateinp" aria-label="Exchange rate, RM for ¥1" /></span>
          <button v-if="!customRate" class="btn ghost sm tog" title="Round the rate up to 3 decimals, e.g. 0.026465 becomes 0.027" @click="roundRate">Round up</button>
          <button v-else class="btn ghost sm tog" @click="customRate = null">Back to {{ rate }}</button>
        </div>
        <p class="muted small" style="margin-top: 8px">An estimate at ¥1 = RM {{ rateUsed }}. CIF, inland charge, port, {{ L.inland.toLowerCase() }} and AP fee are yours to change. Recon and prep are not included. The real duty is set by Customs.</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { calcDuty, offerPricing, agentFeeJpy, typedCif, docketPool, docketBrand, docketLine, type Docket, type DutyRate } from '@aim/core'

// The import price of one car: pick the customs docket, the duty is worked out in the browser. Used for One price cars and for cars with no docket yet.
const emit = defineEmits<{ (e: 'result', v: { importMyr: number | null; rate: number }): void }>()      // the page shows the estimate and the rate used up by the price
const props = defineProps<{ car: any; priceJpy: number; priceNote?: string; docketId?: string | null; lockPrice?: boolean; onePrice?: boolean; cifIncluded?: boolean; cards?: boolean }>()      // cifIncluded: a ready stock car sold CIF: the freight and the agent fee are inside its price
const db = useDb()
const { isStaff } = useAuth()
const ref_ = ref<{ dockets: Docket[]; rates: DutyRate[]; currencies: any[] } | null>(null)
const err = ref(''), rate = ref(0)
const price = ref<number | null>(props.priceJpy || null)
const docket = ref<Docket | null>(null), picking = ref(false), search = ref(''), monthPick = ref(0)
// the model's vehicle type (lots.vehicle_type, set from the model; staff can correct it here and it is kept for every car of that model)
const vtype = ref<'car' | 'non_car'>(props.car?.vehicle_type === 'non_car' ? 'non_car' : 'car'), vtBusy = ref(false), vtNote = ref('')
watch(() => props.car?.vehicle_type, (v) => { vtype.value = v === 'non_car' ? 'non_car' : 'car' })
async function saveType() {
  vtBusy.value = true; vtNote.value = ''
  try {
    if (!props.car?.maker_code || !props.car?.car_code) { vtNote.value = 'Used for this price only (the car has no model code).'; return }
    const { error } = await db.from('scraper_models').update({ vehicle_type: vtype.value, vehicle_type_by: 'staff' }).eq('brand_code', props.car.maker_code).eq('code', props.car.car_code)
    vtNote.value = error ? 'Could not save: ' + error.message : 'Saved for every car of this model. Run node recalc-duty.js to update the saved duty of the open cars.'
  } finally { vtBusy.value = false }
}
const isLite = useLook().isPartner.value      // the Partner version: its wording and its own import fee defaults
const L = isLite ? { inland: 'Carrier fee' } : { inland: 'Inland transfer' }
const farJpy = ref<number | null>(0)      // inland charge in Japan for a car far from the port: typed for this car, not saved
const customRate = ref<number | null>(null)      // a rate typed here (e.g. the rate you really pay); empty = the live rate
const rateUsed = computed(() => (customRate.value && customRate.value > 0 ? customRate.value : rate.value))
const rateIn = computed<number | null>({ get: () => rateUsed.value || null, set: (v) => { customRate.value = v && v > 0 && v !== rate.value ? v : null } })
const roundRate = () => { rateIn.value = Math.ceil(rateUsed.value * 1000 - 1e-9) / 1000 }      // 0.026465 -> 0.027
const port = ref<number | null>(0), inland = ref<number | null>(0), apFee = ref<number | null>(0)
const n = (v: unknown) => (v === null || v === undefined ? null : Number(v))
const knownMonth = computed<number | null>(() => props.car?.mfg_month || props.car?.first_reg_month || null)
const regMonth = computed<number | null>(() => knownMonth.value || monthPick.value || null)
const regYear = computed<number | null>(() => props.car?.first_reg_year || props.car?.mfg_year || null)
watch(() => props.priceJpy, (v) => { price.value = v || null })

const candidates = computed<Docket[]>(() => {
  const r = ref_.value
  if (!r) return []
  const words = search.value.trim().toUpperCase().split(/\s+/).filter(Boolean)
  if (!words.length) { const p = docketPool(r.dockets, props.car).pool; if (p.length) return p.slice(0, 30) }
  const brand = docketBrand(props.car.brand)
  if (!words.length) {                                   // no docket carries the chassis code: list the same model first (NX before LS), then the rest of the make
    const first = String(props.car.model || '').trim().split(/\s+/)[0]!.toUpperCase()
    const same = first ? r.dockets.filter((d) => (!d.currency_code || d.currency_code === 'JPY') && docketBrand(d.brand) === brand && d.model.toUpperCase().startsWith(first)) : []
    if (same.length) return same.slice(0, 30)
  }
  return r.dockets.filter((d) => (!d.currency_code || d.currency_code === 'JPY') && (words.length ? words.every((w) => (docketBrand(d.brand) + ' ' + d.brand + ' ' + d.model).toUpperCase().includes(w)) : docketBrand(d.brand) === brand)).slice(0, 30)
})
function choose(d: Docket) { docket.value = d; picking.value = false; search.value = ''; offerSave() }
// staff choosing on a One price car: save it for every car like this, for this car, or just look (dealers only ever look)
const groups = useGroupDocket()
const saved = ref(''), saveErr = ref('')
async function offerSave() {
  const d = docket.value
  if (!d || !props.onePrice || !isStaff.value || !props.car?.id) return
  saved.value = ''; saveErr.value = ''
  try {
    const car = { ...props.car, mfg_month: regMonth.value, kind: 'op' as const }
    const group = await groups.groupOf(props.car, 'op')
    const cost = await groups.costOf(d, car)
    const dutyText = cost?.duty_myr != null ? `Customs duty will be RM ${Math.round(cost.duty_myr).toLocaleString('en-US')}.` : 'The duty cannot be worked out yet (the register month or the exchange rate is missing).'
    const name = `${props.car.brand} ${props.car.model} ${props.car.grade || ''}`.trim()
    const scope = group ? await groups.choose(d, name, group.cars.length || 1, dutyText, "Don't save")
      : (await askYes(`Use the docket "${d.model}" for ${name} and save it? ${dutyText}`, { title: 'Save this docket', ok: 'Save docket', cancel: "Don't save" })) ? 'one' : null
    if (scope === 'all') {
      const n = await groups.save(d, group!.key, group!.cars, name, { ...car, key: group!.key })
      saved.value = `Saved: used for ${n} car${n === 1 ? '' : 's'} like this, and new ones.`
    } else if (scope === 'one') { await groups.saveOnePrice(d, car); saved.value = 'Saved for this car only.' }
  } catch (e: any) { saveErr.value = /docket_(group|one_price)_save|schema cache/.test(e.message) ? 'Saving is not ready yet: run database update 150.' : e.message }
}
const line = computed(() => (docket.value && regYear.value && regMonth.value ? docketLine(docket.value, regYear.value, regMonth.value) : null))
const duty = computed(() => {
  const r = ref_.value, d = docket.value
  if (!r || !d || !regYear.value || !regMonth.value) return null
  const standardFare = r.currencies.find((c: any) => c.code === (d.currency_code || 'JPY'))?.standard_fare_myr ?? undefined
  return calcDuty({ docket: d, mfgYear: regYear.value, mfgMonth: regMonth.value, rate: rateUsed.value, rates: r.rates, standardFare, vehicleType: vtype.value, cc: d.cc ? undefined : props.car?.engine_cc || undefined })
})
const cifIn = ref<number | null>(null)      // a CIF typed over the standard figure, for this estimate only
const standardCif = computed(() => (price.value ? agentFeeJpy(price.value, undefined, props.onePrice) : null))
const carFee = computed(() => (price.value ? agentFeeJpy(price.value) : null))
const pricing = computed(() => offerPricing({ agentTiers: typedCif(props.cifIncluded ? 0 : cifIn.value), historyJpy: price.value || null, rate: rateUsed.value, dutyMyr: duty.value?.dutyMyr ?? null, portMyr: Number(port.value || 0), inlandMyr: Number(inland.value || 0), apFeeMyr: Number(apFee.value || 0), onePrice: props.onePrice }))

const farMyr = computed(() => Math.round((farJpy.value || 0) * rateUsed.value))
const total = computed(() => (pricing.value.importMyr == null ? null : pricing.value.importMyr + farMyr.value))

watch([total, rateUsed], ([m, r]) => emit('result', { importMyr: m as number | null, rate: r as number }), { immediate: true })
onMounted(async () => {
  try {
    const { data, error } = await db.rpc('car_duty_reference')
    if (error) throw error
    ref_.value = { dockets: (data.dockets || []).map((d: any) => ({ ...d, amt_12m_24m: n(d.amt_12m_24m), amt_24m_36m: n(d.amt_24m_36m), amt_36m_48m: n(d.amt_36m_48m), amt_48m_60m: n(d.amt_48m_60m), amt_60m_plus: n(d.amt_60m_plus) })), rates: (data.rates || []).map((r: any) => ({ ...r, multiplier: Number(r.multiplier) })), currencies: data.currencies || [] }
    rate.value = Number(data.jpy_rate) || 0; port.value = Number(data.port_myr) || 0; inland.value = Number(data.inland_myr) || 0; apFee.value = Number(data.ap_fee_myr) || 0
    if (isLite) { const lf = (await db.rpc('import_fees_lite')).data; if (lf) { port.value = Number(lf.effective.port_myr) || 0; inland.value = Number(lf.effective.inland_myr) || 0; apFee.value = Number(lf.effective.ap_fee_myr) || 0 } }
    const byId = props.docketId ? ref_.value.dockets.find((d) => d.id === props.docketId) : null
    if (byId) docket.value = byId
    else { const p = docketPool(ref_.value.dockets, props.car).pool; if (p.length === 1) docket.value = p[0]!; else picking.value = true }
  } catch (e: any) { err.value = /not allowed|42501/.test(e.message) ? 'The import price is not available for your account.' : /car_duty_reference/.test(e.message) ? 'The import price is not set up yet (database update 47 is missing).' : e.message }
})
</script>

<style scoped>
.ic-cards { display: grid; gap: 14px; min-width: 0; }
.ic-cards > * { min-width: 0; }
.dk { margin-top: 4px; }
.vt { display: grid; gap: 4px; margin-top: 12px; } .vt select { width: 100%; }
.picked { display: flex; justify-content: space-between; align-items: center; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; margin-top: 8px; }
.list { display: grid; gap: 6px; max-height: 240px; overflow: auto; margin: 8px 0; }
.opt { display: flex; justify-content: space-between; gap: 10px; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 12px; cursor: pointer; text-align: left; color: inherit; } .opt:hover { border-color: var(--ac); }
.ratebar { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin: 10px 0 0; }
.inbox { position: relative; display: inline-block; } .inbox .sy { position: absolute; left: 9px; top: 50%; transform: translateY(-50%); color: var(--mu); pointer-events: none; z-index: 1; font-size: 13px; }
.inbox.wide.grow { display: block; flex: 1; min-width: 0; }
.inbox.wide .fee { width: 100%; box-sizing: border-box; height: 38px; text-align: left; padding: 0 9px 0 160px; }
.ratebar .tog { flex: none; white-space: nowrap; width: 150px; justify-content: center; text-align: center; }
@media (max-width: 560px) { .inbox.wide.grow { flex: 1 1 100%; } .ratebar .tog { width: 100%; } }
.warnbox { background: rgba(255, 170, 0, .12); border: 1px solid rgba(255, 170, 0, .4); border-radius: 8px; padding: 8px 10px; font-size: 13px; }
</style>
