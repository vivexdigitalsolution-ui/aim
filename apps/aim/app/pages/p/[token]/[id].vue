<template>
  <div>
    <BackLink :to="`/p/${token}${refCode ? '?ref=' + encodeURIComponent(refCode) : ''}`">All cars</BackLink>
    <div v-if="loading" class="muted" style="margin-top: 14px"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <LinkEnded v-else-if="car?.expired" :whatsapp="car.whatsapp" />
    <div v-else-if="!car" class="card" style="margin-top: 14px">
      <h2>This car is not available any more</h2>
      <p class="muted" style="margin: 6px 0 0">Its auction has closed, or the link was replaced. Please ask us for the newest list.</p>
    </div>

    <template v-else>
      <div class="card" style="padding: 10px; margin-top: 10px">
        <div class="hero shield"><img v-if="photos[pi]" :src="photos[pi]" alt="" /><span v-else class="muted">no photo</span></div>
        <div v-if="photos.length > 1" class="thumbs"><button v-for="(p, i) in photos" :key="p" type="button" class="th shield" :class="{ on: i === pi }" :aria-label="'Photo ' + (i + 1)" @click="pi = i"><img :src="p" loading="lazy" alt="" /></button></div>
      </div>

      <div class="card" style="margin-top: 14px">
        <div class="muted small"><span class="kb" :class="{ op: onePrice }">{{ onePrice ? 'One price' : 'Bidding' }}</span> {{ car.venue }}<template v-if="car.closes_at"> · {{ onePrice ? 'offer ends in' : 'closes in' }} {{ left(car.closes_at) }}</template></div>
        <h1 style="margin-top: 4px">{{ car.title || car.brand + ' ' + car.model }}</h1>
        <div class="kv">
          <div v-for="r in specs" :key="r[0]"><small>{{ r[0] }}</small><b>{{ r[1] }}</b></div>
        </div>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>Price in Malaysia</h2>
        <template v-if="bk">
          <div class="bkr"><span class="lb">Car price<small>¥{{ n(bk.bodyJpy) }}</small></span><span class="vl"><span class="cell"><i>RM</i><span>{{ n(bk.bodyMyr) }}</span></span></span></div>
          <div class="bkr"><span class="lb">Agent fee &amp; shipping (CIF)<small>{{ cifIn == null ? 'our standard figure' : 'your figure' }}</small></span>
            <span class="vl"><span class="inb yen"><i>¥</i><NumInput v-model="cifBox" class="fee" aria-label="CIF in yen" /></span><span class="cell"><i>RM</i><span>{{ n(bk.agentMyr) }}</span></span></span></div>
          <div class="bkr"><span class="lb">Customs duty</span><span class="vl"><span class="cell"><i>RM</i><span>{{ n(bk.duty) }}</span></span></span></div>
          <div class="bkr"><span class="lb">Port clearance</span><span class="vl"><span class="inb"><i>RM</i><NumInput v-model="portIn" class="fee" aria-label="Port clearance in RM" /></span></span></div>
          <div class="bkr"><span class="lb">Carrier fee</span><span class="vl"><span class="inb"><i>RM</i><NumInput v-model="inlandIn" class="fee" aria-label="Carrier fee in RM" /></span></span></div>
          <div class="bkr"><span class="lb">AP fee</span><span class="vl"><span class="inb"><i>RM</i><NumInput v-model="apIn" class="fee" aria-label="AP fee in RM" /></span></span></div>
          <div class="bkr sum"><span class="lb"><b>Import price</b></span><span class="vl"><span class="cell tot"><i>RM</i><b>{{ n(bk.total) }}</b></span></span></div>
          <div class="feebar">
            <span class="muted small">The CIF, port clearance, carrier fee and AP fee are yours to change: the import price recounts as you type.</span>
            <button v-if="changed" type="button" class="btn ghost sm" @click="resetFees">Use our figures</button>
          </div>
        </template>
        <table v-else class="spec">
          <tr><td>Car (body price)</td><td class="r">RM {{ n(car.body_myr) }}</td></tr>
          <tr><td>Agent fee &amp; shipping</td><td class="r">RM {{ n(car.agent_myr) }}</td></tr>
          <tr class="sum"><td><b>Import price</b></td><td class="r"><b>RM {{ n(car.import_myr) }}</b></td></tr>
        </table>
        <div class="muted small" style="margin-top: 8px">{{ car.basis }}. A guide, not a promise: {{ onePrice ? 'the One price is fixed, duty and fees as shown' : 'the final price is set at the auction' }}. Prices as at {{ fmtMytDateTime(car.published_at) }} MYT.</div>
      </div>

      <div class="card cta" style="margin-top: 14px">
        <h2>Interested in this car?</h2>
        <p v-if="onePrice" class="muted small" style="margin: 4px 0 8px">This is a One price car: it is sold at its fixed price to the first buyer, with no bidding. The first to confirm gets it.</p>
        <p class="muted small" style="margin: 4px 0 12px">Tell us and we will contact you. To bid or buy you need an account with us: we will send you the invitation, agree the terms of payment and the CIF price of this car with you first, then we bid or buy for you.</p>
        <div v-if="sent" class="okmsg">Thank you. We have your details and will contact you soon.</div>
        <template v-else>
          <div class="row wrap" style="gap: 8px; justify-content: flex-start">
            <WaButton v-if="car.whatsapp" :href="waLink">WhatsApp: I want this car</WaButton>
            <button v-if="!onePrice" type="button" class="btn cb" :class="{ ghost: !!car.whatsapp, sel: kind === 'bid' }" @click="pick('bid')">I want to bid</button>
            <button type="button" class="btn cb" :class="{ ghost: true, sel: kind === 'buy' }" @click="pick('buy')">I want to buy</button>
            <button type="button" class="btn cb" :class="{ ghost: true, sel: kind === 'ask' }" @click="pick('ask')">Ask a question</button>
          </div>
          <form v-if="kind" class="frm" @submit.prevent="send">
            <label class="f">Your name<input v-model="f.name" required maxlength="120" autocomplete="name" /></label>
            <label class="f">Company<input v-model="f.company" maxlength="160" autocomplete="organization" /></label>
            <label class="f">Phone / WhatsApp<input v-model="f.phone" required inputmode="tel" maxlength="24" autocomplete="tel" placeholder="60123456789" /></label>
            <label class="f">Email (optional)<input v-model="f.email" type="email" maxlength="160" autocomplete="email" /></label>
            <label class="f">{{ kind === 'ask' ? 'Your question' : 'Anything we should know (optional)' }}<textarea v-model="f.message" rows="3" maxlength="1000" :required="kind === 'ask'" /></label>
            <div v-if="err" class="err">{{ err }}</div>
            <button class="btn" :disabled="busy">{{ busy ? 'Sending ...' : kind === 'ask' ? 'Send my question' : kind === 'bid' ? 'Send: I want to bid' : 'Send: I want to buy' }}</button>
          </form>
        </template>
      </div>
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
const lot = route.params.id as string
const refCode = (route.query.ref as string) || ''
const car = ref<any>(null), loading = ref(true), pi = ref(0)
const onePrice = computed(() => car.value?.kind === 'one_price')
const kind = ref<'' | 'ask' | 'bid' | 'buy'>(''), sent = ref(false), busy = ref(false), err = ref('')
// the working: CIF (yen) and three fees (RM) start at ours and can be typed over
const cifIn = ref<number | null>(null), portOwn = ref<number | null>(null), inlandOwn = ref<number | null>(null), apOwn = ref<number | null>(null)
const has = computed(() => car.value && car.value.body_jpy > 0 && car.value.rate > 0 && car.value.duty_myr != null && car.value.agent_jpy != null)
const cifBox = computed({ get: () => cifIn.value ?? car.value?.agent_jpy ?? null, set: (v: number | null) => { cifIn.value = v == null || v === car.value?.agent_jpy ? null : v } })
const portIn = computed({ get: () => portOwn.value ?? car.value?.port_myr ?? 0, set: (v: number | null) => { portOwn.value = v == null || v === car.value?.port_myr ? null : v } })
const inlandIn = computed({ get: () => inlandOwn.value ?? car.value?.inland_myr ?? 0, set: (v: number | null) => { inlandOwn.value = v == null || v === car.value?.inland_myr ? null : v } })
const apIn = computed({ get: () => apOwn.value ?? car.value?.ap_fee_myr ?? 0, set: (v: number | null) => { apOwn.value = v == null || v === car.value?.ap_fee_myr ? null : v } })
const changed = computed(() => cifIn.value != null || portOwn.value != null || inlandOwn.value != null || apOwn.value != null)
function resetFees() { cifIn.value = portOwn.value = inlandOwn.value = apOwn.value = null }
// whole RM on every line, so the lines add up to the total (the same rounding as the staff page)
const bk = computed(() => {
  if (!has.value) return null
  const c = car.value, rate = Number(c.rate), agentJpy = Number(cifBox.value || 0)
  const bodyMyr = Math.round(c.body_jpy * rate), agentMyr = Math.round(agentJpy * rate), duty = Math.round(c.duty_myr)
  const port = Math.round(Number(portIn.value || 0)), inland = Math.round(Number(inlandIn.value || 0)), ap = Math.round(Number(apIn.value || 0))
  return { bodyJpy: c.body_jpy, bodyMyr, agentMyr, duty, total: bodyMyr + agentMyr + duty + port + inland + ap }
})
const f = reactive({ name: '', company: '', phone: '', email: '', message: '' })
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
const photos = computed<string[]>(() => (Array.isArray(car.value?.photos) ? car.value.photos : []))
const gradeParts = computed(() => { const g = String(car.value?.grade || '').trim(), m = g.match(/^(\d+(?:\.\d+)?)([A-Z])$/); return { auction: m ? m[1]! : g || null, interior: car.value?.interior_grade || (m ? m[2]! : null) } })
const specs = computed(() => {
  const c = car.value || {}
  return ([['Year', c.year], ['Mileage', c.km != null ? Number(c.km).toLocaleString('en-US') + ' km' : null], ['Auction grade', gradeParts.value.auction], ['Interior', gradeParts.value.interior], ['Engine', c.cc ? Number(c.cc).toLocaleString('en-US') + ' cc' : null], ['Transmission', c.transmission], ['Fuel', c.fuel], ['Drive', c.drive], ['Colour', c.color]] as [string, any][]).filter((r) => r[1] != null && r[1] !== '')
})
// the WhatsApp message to us names the car, so whoever answers knows which one without asking
const refNo = computed(() => lot.replace(/-/g, '').slice(0, 8).toUpperCase())
const carUrl = computed(() => (import.meta.client ? `${location.origin}${route.path}${refCode ? '?ref=' + encodeURIComponent(refCode) : ''}` : ''))
const waText = computed(() => {
  const c = car.value || {}, g = gradeParts.value
  const lines = [`Hello, I am interested in this ${onePrice.value ? 'One price' : 'auction'} car from your Japan auction list:`, '', c.title || `${c.brand} ${c.model}`,
    [c.year, c.km != null ? Number(c.km).toLocaleString('en-US') + ' km' : null, g.auction ? 'Grade ' + g.auction + (g.interior ? ' / Int. ' + g.interior : '') : null, c.venue].filter(Boolean).join(' · '),
    `Reference: ${refNo.value}`]
  if (bk.value) lines.push(`Import price shown: RM ${n(bk.value.total)}` + (changed.value ? ` (my figures: CIF ¥${n(cifBox.value)}, port RM ${n(portIn.value)}, carrier fee RM ${n(inlandIn.value)}, AP fee RM ${n(apIn.value)})` : ''))
  else if (c.import_myr != null) lines.push(`Import price shown: RM ${n(c.import_myr)}`)
  lines.push('', `Car page: ${carUrl.value}`)
  return lines.join('\n')
})
const waLink = computed(() => `https://wa.me/${car.value.whatsapp}?text=${encodeURIComponent(waText.value)}`)
function pick(k: 'ask' | 'bid' | 'buy') { kind.value = k; err.value = '' }
async function send() {
  busy.value = true; err.value = ''
  try {
    const { error } = await db.rpc('promo_lead_submit', { p_token: token, p_lot: lot, p_kind: kind.value, p_name: f.name, p_company: f.company, p_phone: f.phone, p_email: f.email, p_message: f.message + (changed.value && bk.value ? `\n\n[Figures tried on the page: CIF ¥${n(cifBox.value)}, port RM ${n(portIn.value)}, carrier fee RM ${n(inlandIn.value)}, AP fee RM ${n(apIn.value)} = import price RM ${n(bk.value.total)}]` : ''), p_ref: refCode || null })
    if (error) throw error
    sent.value = true
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
onMounted(async () => {
  try { const { data } = await db.rpc('promo_car', { p_token: token, p_lot: lot }); car.value = data } catch { car.value = null } finally { loading.value = false }
})
</script>

<style scoped>
.kb { display: inline-block; font-size: 11.5px; font-weight: 700; letter-spacing: .3px; padding: 3px 10px; border-radius: 999px; background: var(--s2); border: 1px solid var(--line); color: var(--mu); margin-right: 4px; } .kb.op { background: var(--ac); border-color: var(--ac); color: var(--onac, #1a0b05); }
.hero { aspect-ratio: 4 / 3; background: var(--s2); border-radius: 10px; overflow: hidden; display: grid; place-items: center; }
.hero img { width: 100%; height: 100%; object-fit: contain; }
.thumbs { display: flex; gap: 6px; overflow-x: auto; margin-top: 8px; }
.thumbs .th { width: 72px; height: 54px; padding: 0; border-radius: 6px; cursor: pointer; opacity: .65; border: 2px solid transparent; flex: none; overflow: hidden; background: var(--s2); }
.thumbs .th img { width: 100%; height: 100%; object-fit: cover; display: block; }
.thumbs .th.on { opacity: 1; border-color: var(--ac); }
.kv { display: grid; grid-template-columns: repeat(auto-fill, minmax(130px, 1fr)); gap: 8px; margin-top: 12px; }
.kv div { background: var(--s2); border-radius: 10px; padding: 8px 10px; display: flex; flex-direction: column; min-width: 0; }
.kv small { color: var(--mu); font-size: 11px; } .kv b { font-size: 14px; }
.spec { width: 100%; border-collapse: collapse; margin-top: 6px; } .spec td { padding: 7px 0; border-bottom: 1px solid var(--line); } .spec td:first-child { color: var(--mu); }
.r { text-align: right; } .sum td { border-top: 2px solid var(--line); color: inherit !important; font-size: 17px; }
.bkr { display: flex; justify-content: space-between; align-items: center; gap: 12px; padding: 8px 0; border-bottom: 1px solid var(--line); min-height: 56px; box-sizing: border-box; }
.bkr .lb { display: grid; gap: 1px; min-width: 0; color: var(--mu); }
.bkr .lb small { font-size: 12px; color: var(--mu2); }
.bkr .vl { display: flex; align-items: center; justify-content: flex-end; gap: 8px; flex: none; }
.bkr.sum { border-top: 2px solid var(--line); border-bottom: 0; font-size: 18px; } .bkr.sum .lb { color: inherit; }
/* every amount sits in a 150 px column: the RM at its left edge, the figure at its right edge, whether it is typed or worked out */
.cell, .inb { position: relative; display: flex; align-items: center; justify-content: space-between; width: 150px; flex: none; box-sizing: border-box; }
.cell { padding: 0 11px; height: 40px; font-variant-numeric: tabular-nums; }
.cell i, .inb i { font-style: normal; color: var(--mu); font-size: 13px; }
.inb i { position: absolute; left: 11px; top: 50%; transform: translateY(-50%); pointer-events: none; z-index: 1; }
.inb input { width: 100%; box-sizing: border-box; height: 40px; padding: 0 11px 0 38px; text-align: right; }
.inb.yen { width: 128px; flex: 0 1 128px; min-width: 96px; }
.inb.yen input { padding-left: 30px; }
.feebar { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap; margin-top: 10px; }
@media (max-width: 480px) { .bkr { flex-wrap: wrap; } .bkr .vl { width: 100%; } .inb.yen { flex: 1 1 auto; width: auto; } }
.cb { display: inline-flex; align-items: center; justify-content: center; box-sizing: border-box; height: 42px; padding: 0 18px; line-height: 1; text-decoration: none; white-space: nowrap; }
.cb.wa { color: #fff; font-weight: 700; } .cb:focus:not(:focus-visible) { outline: none; }
.cb.sel.ghost { border-color: var(--ac); color: var(--ac); background: rgba(255, 106, 61, .12); }
.frm { display: grid; gap: 10px; margin-top: 14px; }
.frm textarea { width: 100%; }
</style>
