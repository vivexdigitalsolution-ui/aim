<template>
  <div class="om">
    <h1>Company profile</h1>
    <p class="sub">One place for the company's details: the facts shown to partners and staff, and everything printed on a dealer invoice. Invoice changes apply to invoices issued from now on.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <form v-else-if="d" novalidate @submit.prevent="save">
      <p v-if="!isAdmin" class="card muted">Read only: only an admin can change this page.</p>
      <p v-if="noProfile" class="card warnline">The extra company facts (Japanese name, licence, website and so on) need database update 105. Until it is run, only the invoice details can be saved.</p>
      <ScrollRow class="tabrow"><div ref="tabsEl" class="tabs" role="tablist" aria-label="Sections">
        <div ref="pillEl" class="pill" />
        <button v-for="x in TABS" :key="x.key" type="button" role="tab" :class="{ on: tab === x.key }" :aria-selected="tab === x.key" @click="tab = x.key">{{ x.label }}</button>
      </div></ScrollRow>
      <fieldset :disabled="!isAdmin" class="omplain">
        <div v-show="tab === 'profile'" class="pane">
          <div class="card" aria-label="Company">
            <h2>Company</h2>
            <div class="omgrid">
              <label class="f omwide">Company name (English, as printed on invoices)<input v-model="f.company_name" placeholder="Public Auto World Japan Co., Ltd." /></label>
              <label class="f omwide">Company name in Japanese<input v-model="f.name_ja" lang="ja" /></label>
              <label class="f">Representative<input v-model="f.representative" /></label>
              <label class="f">Established<input v-model="f.established" placeholder="e.g. April 2015" /></label>
              <label class="f">Corporate number (法人番号)<input v-model="f.reg_no" inputmode="numeric" /></label>
              <label class="f">Used-car dealer licence (古物商許可)<input v-model="f.licence_no" /></label>
            </div>
          </div>
          <div class="card" aria-label="Contact">
            <h2>Contact</h2>
            <div class="omgrid">
              <label class="f omwide">Address (English, printed on invoices)<textarea v-model="f.address" rows="3" /></label>
              <label class="f omwide">Address in Japanese<textarea v-model="f.address_ja" rows="2" lang="ja" /></label>
              <label class="f">Telephone<input v-model="f.tel" type="tel" /></label>
              <label class="f">WhatsApp<input v-model="f.whatsapp" type="tel" /></label>
              <label class="f">Email<input v-model="f.email" type="email" /></label>
              <label class="f">Website<input v-model="f.website" placeholder="www.paw-j.com" /></label>
              <label class="f omwide">Opening hours<input v-model="f.hours" placeholder="e.g. Mon to Fri 9:00 to 18:00 (Japan time)" /></label>
            </div>
          </div>
          <div class="card" aria-label="About the company">
            <h2>About the company</h2>
            <label class="f">A short introduction (shown to our marketing people and distributors to present us)<textarea v-model="f.about" rows="5" /></label>
          </div>
        </div>

        <div v-show="tab === 'logo'" class="pane">
          <div class="card" aria-label="Logo and signature">
            <h2>Logo and signature</h2>
            <div class="omgrid">
              <div v-for="k in PICS" :key="k[0]">
                <label class="f">{{ k[1] }} (PNG with a see-through background is best)<input type="file" accept="image/png,image/jpeg" @change="pick(k[0], $event)" /></label>
                <div class="ompic"><img v-if="pic[k[0]]" :src="pic[k[0]]!" :alt="k[1]" /><span v-else>No {{ k[1].toLowerCase() }} yet</span></div>
                <button v-if="pic[k[0]] && isAdmin" type="button" class="btn ghost sm omb" @click="setPic(k[0], '')">Remove</button>
              </div>
            </div>
            <p class="muted small">The signature prints automatically on every issued invoice. The logo is also shown to marketing people and distributors; the signature never is.</p>
          </div>
        </div>

        <div v-show="tab === 'bank'" class="pane">
          <div class="card" aria-label="Bank information">
            <h2>Bank information</h2>
            <p class="muted small">Printed on the invoice and shown to dealers in My payments. Type it from the bank's own record and check every digit.</p>
            <div class="omgrid">
              <label class="f">Bank name<input v-model="f.bank_name" /></label>
              <label class="f">Account number<input v-model="f.bank_account" inputmode="numeric" /></label>
              <label class="f">Branch code<input v-model="f.bank_branch" /></label>
              <label class="f">SWIFT code<input v-model="f.bank_swift" /></label>
              <label class="f omwide">Beneficiary<input v-model="f.bank_beneficiary" /></label>
              <label class="f omwide">Bank address<textarea v-model="f.bank_address" rows="2" /></label>
              <label class="f omwide">Beneficiary address<textarea v-model="f.beneficiary_address" rows="2" /></label>
            </div>
            <template v-if="!f.bank_account && d.jp_account"><p class="muted small">Dealers see this now (typed earlier in Money settings). Filling in the boxes above replaces it.</p><p class="small" style="white-space: pre-line">{{ d.jp_account }}</p></template>
          </div>
        </div>

        <div v-show="tab === 'invoice'" class="pane">
          <div class="card" aria-label="Invoice number">
            <h2>Invoice number</h2>
            <p class="muted small">Given when an invoice is issued. It restarts at 1 each year. Parts you can use: <b>{YYYY}</b> year, <b>{YY}</b> short year, <b>{MM}</b> month, <b>{SEQ}</b> running number; any other text stays as typed, for example PAWJ-{YY}-{SEQ}.</p>
            <div class="omgrid">
              <label class="f">Format<input v-model="f.no_format" /></label>
              <label class="f">Digits in the running number<select v-model.number="f.no_digits"><option v-for="n in [1, 2, 3, 4, 5, 6]" :key="n" :value="n">{{ n }}</option></select></label>
              <label class="f">Next running number in {{ d.year }}<input v-model="nextSeq" inputmode="numeric" /></label>
            </div>
            <p>The next invoice will be <b>{{ preview }}</b>.<span class="muted small"> A number already used is skipped. Past the chosen digits it simply gets longer.</span></p>
          </div>
  
          <div class="card" aria-label="Shipping">
            <h2>Ports and shipping</h2>
            <p class="muted small">One port on each line. The first is filled in on a new order; staff choose the confirmed port on the order.</p>
            <div class="omgrid">
              <label class="f">Ports of loading<textarea v-model="loading_" rows="5" /></label>
              <label class="f">Ports of discharge<textarea v-model="discharge_" rows="5" /></label>
              <label class="f">Usual shipping term<input v-model="f.ship_term" /></label>
            </div>
          </div>
  
          <div class="card" aria-label="Wording">
            <h2>Wording</h2>
            <label class="f">Line under the total<input v-model="f.below_total" /></label>
            <label class="f">Terms &amp; conditions (one paragraph on each line)<textarea v-model="f.terms" rows="12" /></label>
            <p class="muted small">Filled in on each invoice: <b>{deposit_pct}</b>, <b>{balance_pct}</b>, <b>{deposit_days}</b>, <b>{deposit_due}</b>, <b>{invoice_no}</b>, <b>{email}</b>.</p>
          </div>
        </div>
      </fieldset>
      <div v-if="isAdmin" class="omrow omsavebar"><button class="btn omb" :disabled="busy">{{ busy ? 'Saving ...' : 'Save' }}</button><span v-if="sMsg" role="status" class="small" :class="{ ombad: bad }">{{ sMsg }}</span></div>
    </form>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { profile } = useAuth()
const isAdmin = computed(() => profile.value?.role === 'admin')
const noProfile = ref(false), tab = ref('profile'), tabsEl = ref<HTMLElement>(), pillEl = ref<HTMLElement>()
const TABS = [{ key: 'profile', label: 'Company profile' }, { key: 'logo', label: 'Logo and signature' }, { key: 'bank', label: 'Bank' }, { key: 'invoice', label: 'Invoices and shipping' }]
useSlidePill(tabsEl, pillEl, 'button.on', false, () => tab.value)
const d = ref<any>(null), loading = ref(true), err = ref(''), busy = ref(false), sMsg = ref(''), bad = ref(false)
const PKEYS = ['name_ja', 'address_ja', 'representative', 'established', 'reg_no', 'licence_no', 'website', 'whatsapp', 'hours', 'about']
const KEYS = ['company_name', 'address', 'tel', 'email', 'bank_name', 'bank_account', 'bank_branch', 'bank_swift', 'bank_beneficiary', 'bank_address', 'beneficiary_address', 'below_total', 'terms', 'ship_term', 'no_format']
const PICS: ['logo' | 'sign', string][] = [['logo', 'Logo'], ['sign', 'Signature']]
const f = reactive<Record<string, any>>({}), loading_ = ref(''), discharge_ = ref(''), nextSeq = ref(''), seqWas = ref('')
const pic = reactive<Record<string, string | null>>({ logo: null, sign: null }), newPic = reactive<Record<string, string>>({})

function setPic(k: 'logo' | 'sign', data: string) { pic[k] = data || null; newPic[k] = data }
/** The picture is made small enough to keep with the invoice; a see-through background stays see-through. */
async function pick(k: 'logo' | 'sign', ev: Event) {
  const file = (ev.target as HTMLInputElement).files?.[0]
  if (!file) return
  sMsg.value = ''
  try {
    const url = URL.createObjectURL(file)
    const img = await new Promise<HTMLImageElement>((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error()); i.src = url })
    let width = Math.min(img.naturalWidth, 600), out = ''
    do {
      const c = document.createElement('canvas')
      c.width = Math.round(width); c.height = Math.max(1, Math.round(img.naturalHeight * (width / img.naturalWidth)))
      c.getContext('2d')!.drawImage(img, 0, 0, c.width, c.height)
      out = c.toDataURL('image/png'); width *= 0.8
    } while (out.length > 800000 && width > 100)
    URL.revokeObjectURL(url)
    setPic(k, out)
  } catch { bad.value = true; sMsg.value = 'That file is not a picture we can read. Use a PNG or JPG.' }
}

const preview = computed(() => {
  if (!d.value) return ''
  if (f.no_format === d.value.data.no_format && Number(f.no_digits) === Number(d.value.data.no_digits) && nextSeq.value === seqWas.value) return d.value.next_no
  const now = new Date(), y = String(d.value.year), seq = String(Number(nextSeq.value) || 1)
  return String(f.no_format || '').replaceAll('{YYYY}', y).replaceAll('{YY}', y.slice(2)).replaceAll('{MM}', String(now.getMonth() + 1).padStart(2, '0')).replaceAll('{SEQ}', seq.padStart(Number(f.no_digits) || 3, '0'))
})

async function load() {
  const { data, error } = await db.rpc('money_inv_setup_get')
  if (error) throw error
  d.value = data
  const pr = await db.rpc('company_profile_get')
  noProfile.value = !!pr.error
  const px: any = (pr.data as any)?.data || {}
  for (const k of PKEYS) f[k] = px[k] ?? ''
  const x: any = (data as any).data
  for (const k of KEYS) f[k] = x[k] ?? ''
  f.no_digits = Number(x.no_digits) || 3
  loading_.value = (x.loading_ports || []).join('\n'); discharge_.value = (x.discharge_ports || []).join('\n')
  nextSeq.value = seqWas.value = String(d.value.next_seq)
  pic.logo = d.value.logo; pic.sign = d.value.sign
  delete newPic.logo; delete newPic.sign
}
async function save() {
  busy.value = true; sMsg.value = ''; bad.value = false
  if (!noProfile.value) {
    const pe = await db.rpc('company_profile_save', { p: Object.fromEntries(PKEYS.map((k) => [k, String(f[k] ?? '')])) })
    if (pe.error) { busy.value = false; bad.value = true; sMsg.value = pe.error.message; return }
  }
  const p: Record<string, unknown> = Object.fromEntries(KEYS.map((k) => [k, String(f[k] ?? '')]))
  Object.assign(p, { no_digits: f.no_digits, loading_ports: loading_.value.split('\n'), discharge_ports: discharge_.value.split('\n') }, newPic)
  if (nextSeq.value !== seqWas.value) p.next_seq = nextSeq.value.replace(/\D/g, '')
  const { error } = await db.rpc('money_inv_setup_save', { p })
  busy.value = false
  if (error) { bad.value = true; sMsg.value = error.message; return }
  sMsg.value = 'Saved'
  await load().catch((e) => { err.value = e.message })
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = omMissing(e) ? 'To set up the company details, run supabase/migrations/82_japan_invoice.sql in the Supabase SQL Editor.' : e.message } finally { loading.value = false } })
</script>

<style scoped>
.tabrow { margin: 6px 0 14px; }
.tabs { position: relative; display: flex; gap: 4px; background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 5px; min-width: max-content; }
.tabs .pill { top: 5px; bottom: 5px; height: auto; right: auto; border-radius: 9px; }
.tabs button { position: relative; z-index: 1; flex: 1 0 auto; background: none; border: 0; color: var(--mu); font: inherit; padding: 9px 18px; border-radius: 9px; cursor: pointer; transition: color .25s; white-space: nowrap; }
.tabs button:hover { color: var(--tx); } .tabs button.on { color: var(--onac, #1a0b05); font-weight: 700; }
.pane { display: grid; gap: 14px; grid-template-columns: minmax(0, 1fr); animation: rise .35s ease; }
.pane .card { margin-bottom: 0; }
@keyframes rise { from { opacity: 0; transform: translateY(8px); } to { opacity: 1; transform: none; } }
@media (prefers-reduced-motion: reduce) { .pane { animation: none; } }
</style>
