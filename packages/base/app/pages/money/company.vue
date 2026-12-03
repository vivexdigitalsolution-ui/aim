<template>
  <div class="om">
    <NuxtLink to="/money" class="ac">‹ Orders &amp; money</NuxtLink>
    <h1 style="margin-top: 8px">Japan company</h1>
    <p class="sub">Everything printed on a dealer invoice. Changes apply to invoices issued from now on.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted">Loading ...</div>
    <form v-else-if="d" novalidate @submit.prevent="save">
      <p v-if="!isAdmin" class="card muted">Read only: only an admin can change this page.</p>
      <fieldset :disabled="!isAdmin" class="omplain">
        <div class="card" aria-label="Company">
          <h2>Company</h2>
          <div class="omgrid">
            <label class="f omwide">Company name<input v-model="f.company_name" placeholder="As it is printed" /></label>
            <label class="f omwide">Address<textarea v-model="f.address" rows="3" /></label>
            <label class="f">Telephone<input v-model="f.tel" /></label>
            <label class="f">Email<input v-model="f.email" type="email" /></label>
          </div>
        </div>

        <div class="card" aria-label="Logo and signature">
          <h2>Logo and signature</h2>
          <div class="omgrid">
            <div v-for="k in PICS" :key="k[0]">
              <label class="f">{{ k[1] }} (PNG with a see-through background is best)<input type="file" accept="image/png,image/jpeg" @change="pick(k[0], $event)" /></label>
              <div class="ompic"><img v-if="pic[k[0]]" :src="pic[k[0]]!" :alt="k[1]" /><span v-else>No {{ k[1].toLowerCase() }} yet</span></div>
              <button v-if="pic[k[0]] && isAdmin" type="button" class="btn ghost sm omb" @click="setPic(k[0], '')">Remove</button>
            </div>
          </div>
          <p class="muted small">The signature prints automatically on every issued invoice.</p>
        </div>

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
      </fieldset>
      <div v-if="isAdmin" class="omrow omsavebar"><button class="btn omb" :disabled="busy">{{ busy ? 'Saving ...' : 'Save' }}</button><span v-if="sMsg" role="status" class="small" :class="{ ombad: bad }">{{ sMsg }}</span></div>
    </form>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { profile } = useAuth()
const isAdmin = computed(() => profile.value?.role === 'admin')
const d = ref<any>(null), loading = ref(true), err = ref(''), busy = ref(false), sMsg = ref(''), bad = ref(false)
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
  const p: Record<string, unknown> = Object.fromEntries(KEYS.map((k) => [k, String(f[k] ?? '')]))
  Object.assign(p, { no_digits: f.no_digits, loading_ports: loading_.value.split('\n'), discharge_ports: discharge_.value.split('\n') }, newPic)
  if (nextSeq.value !== seqWas.value) p.next_seq = nextSeq.value.replace(/\D/g, '')
  const { error } = await db.rpc('money_inv_setup_save', { p })
  busy.value = false
  if (error) { bad.value = true; sMsg.value = error.message; return }
  sMsg.value = 'Saved'
  await load().catch((e) => { err.value = e.message })
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = omMissing(e) ? 'To set up the Japan company, run supabase/migrations/82_japan_invoice.sql in the Supabase SQL Editor.' : e.message } finally { loading.value = false } })
</script>
