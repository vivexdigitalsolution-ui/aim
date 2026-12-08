<template>
  <div>
    <NuxtLink :to="{ path: `/p/${token}`, query: refCode ? { ref: refCode } : {} }" class="ac small">← All cars</NuxtLink>
    <div v-if="loading" class="muted" style="margin-top: 14px">Loading ...</div>
    <div v-else-if="!car" class="card" style="margin-top: 14px">
      <h2>This car is not available any more</h2>
      <p class="muted" style="margin: 6px 0 0">Its auction has closed, or the link was replaced. Please ask us for the newest list.</p>
    </div>

    <template v-else>
      <div class="card" style="padding: 10px; margin-top: 10px">
        <div class="hero"><img v-if="photos[pi]" :src="photos[pi]" alt="" /><span v-else class="muted">no photo</span></div>
        <div v-if="photos.length > 1" class="thumbs"><img v-for="(p, i) in photos" :key="p" :src="p" :class="{ on: i === pi }" loading="lazy" alt="" @click="pi = i" /></div>
      </div>

      <div class="card" style="margin-top: 14px">
        <div class="muted small">{{ car.venue }} · closes in {{ left(car.closes_at) }}</div>
        <h1 style="margin-top: 4px">{{ car.title || car.brand + ' ' + car.model }}</h1>
        <div class="kv">
          <div v-for="r in specs" :key="r[0]"><small>{{ r[0] }}</small><b>{{ r[1] }}</b></div>
        </div>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>Price in Malaysia</h2>
        <table class="spec">
          <tr><td>Car (body price)</td><td class="r">RM {{ n(car.body_myr) }}</td></tr>
          <tr><td>Agent fee &amp; shipping</td><td class="r">RM {{ n(car.agent_myr) }}</td></tr>
          <tr class="sum"><td><b>Import price</b></td><td class="r"><b>RM {{ n(car.import_myr) }}</b></td></tr>
        </table>
        <div class="muted small" style="margin-top: 6px">Includes duty, port clearance, inland transfer and AP fee. {{ car.basis }}. A guide, not a promise: the final price is set at the auction. Prices as at {{ fmtMytDateTime(car.published_at) }} MYT.</div>
      </div>

      <div class="card cta" style="margin-top: 14px">
        <h2>Interested in this car?</h2>
        <p class="muted small" style="margin: 4px 0 12px">Tell us and we will contact you. To bid or buy you need an account with us: we will send you the invitation, agree the terms of payment and the CIF price of this car with you first, then we bid or buy for you.</p>
        <div v-if="sent" class="okmsg">Thank you. We have your details and will contact you soon.</div>
        <template v-else>
          <div class="row wrap" style="gap: 8px; justify-content: flex-start">
            <button class="btn" :class="{ ghost: kind !== 'bid' }" @click="pick('bid')">I want to bid</button>
            <button class="btn" :class="{ ghost: kind !== 'buy' }" @click="pick('buy')">I want to buy</button>
            <button class="btn" :class="{ ghost: kind !== 'ask' }" @click="pick('ask')">Ask a question</button>
            <a v-if="car.whatsapp" :href="waLink" target="_blank" rel="noopener" class="btn ghost" style="text-decoration: none">WhatsApp us</a>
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
const kind = ref<'' | 'ask' | 'bid' | 'buy'>(''), sent = ref(false), busy = ref(false), err = ref('')
const f = reactive({ name: '', company: '', phone: '', email: '', message: '' })
const n = (v: number | null | undefined) => (v == null ? '—' : Math.round(Number(v)).toLocaleString('en-US'))
const left = (iso: string) => timeLeft(iso, now.value).label
const photos = computed<string[]>(() => (Array.isArray(car.value?.photos) ? car.value.photos : []))
const specs = computed(() => {
  const c = car.value || {}
  return ([['Year', c.year], ['Mileage', c.km != null ? Number(c.km).toLocaleString('en-US') + ' km' : null], ['Auction grade', c.grade], ['Interior', c.interior_grade], ['Engine', c.cc ? Number(c.cc).toLocaleString('en-US') + ' cc' : null], ['Transmission', c.transmission], ['Fuel', c.fuel], ['Drive', c.drive], ['Colour', c.color]] as [string, any][]).filter((r) => r[1] != null && r[1] !== '')
})
const waLink = computed(() => `https://wa.me/${car.value.whatsapp}?text=${encodeURIComponent(`Hello, I am interested in ${car.value.title || ''} (Japan auction list).`)}`)
function pick(k: 'ask' | 'bid' | 'buy') { kind.value = k; err.value = '' }
async function send() {
  busy.value = true; err.value = ''
  try {
    const { error } = await db.rpc('promo_lead_submit', { p_token: token, p_lot: lot, p_kind: kind.value, p_name: f.name, p_company: f.company, p_phone: f.phone, p_email: f.email, p_message: f.message, p_ref: refCode || null })
    if (error) throw error
    sent.value = true
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
onMounted(async () => {
  try { const { data } = await db.rpc('promo_car', { p_token: token, p_lot: lot }); car.value = data } catch { car.value = null } finally { loading.value = false }
})
</script>

<style scoped>
.hero { aspect-ratio: 4 / 3; background: var(--s2); border-radius: 10px; overflow: hidden; display: grid; place-items: center; }
.hero img { width: 100%; height: 100%; object-fit: contain; }
.thumbs { display: flex; gap: 6px; overflow-x: auto; margin-top: 8px; }
.thumbs img { width: 72px; height: 54px; object-fit: cover; border-radius: 6px; cursor: pointer; opacity: .65; border: 2px solid transparent; flex: none; }
.thumbs img.on { opacity: 1; border-color: var(--ac); }
.kv { display: grid; grid-template-columns: repeat(auto-fill, minmax(130px, 1fr)); gap: 8px; margin-top: 12px; }
.kv div { background: var(--s2); border-radius: 10px; padding: 8px 10px; display: flex; flex-direction: column; min-width: 0; }
.kv small { color: var(--mu); font-size: 11px; } .kv b { font-size: 14px; }
.spec { width: 100%; border-collapse: collapse; margin-top: 6px; } .spec td { padding: 7px 0; border-bottom: 1px solid var(--line); } .spec td:first-child { color: var(--mu); }
.r { text-align: right; } .sum td { border-top: 2px solid var(--line); color: inherit !important; font-size: 17px; }
.frm { display: grid; gap: 10px; margin-top: 14px; }
.frm textarea { width: 100%; }
</style>
