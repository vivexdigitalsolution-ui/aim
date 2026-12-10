<template>
  <Teleport to="body">
    <div class="omover pawover" role="dialog" aria-label="Invoice" @click.self="$emit('close')">
      <div class="pawwrap">
        <div class="pawbar noprint">
          <button type="button" class="btn omb" :disabled="!v" @click="print">Print or save as PDF</button>
          <button type="button" class="btn ghost omb pawclose" @click="$emit('close')">Close</button>
        </div>
        <div v-if="err || !v" class="omdialog" style="margin: 0 auto">{{ err || 'Loading ...' }}</div>
        <div v-else class="pawfit" :style="{ zoom }">
          <div ref="sheet" class="paw" :style="{ zoom: shrink, minHeight: Math.floor(1118 / shrink) + 'px' }">
            <div v-if="v.status === 'cancelled' || v.status === 'resold'" class="pawvoid">CANCELLED</div>
            <div class="pawhead">
              <div class="pawlogo"><img v-if="v.logo" :src="v.logo" alt="" /></div>
              <div class="pawco">
                <div class="pawname">{{ up(s.company_name) }}</div>
                <div class="pawaddr">{{ wrap(s.address, 36) }}</div>
                <div v-if="s.tel">TEL {{ s.tel }}</div>
                <div v-if="s.email">{{ s.email }}</div>
              </div>
              <div class="pawtitle">INVOICE</div>
            </div>

            <div class="pawtop">
              <div class="pawbill">
                <div class="pawband">BILL TO</div>
                <div class="pawbuyer">{{ up(b.company) }}</div>
                <div class="pawaddr">{{ up(wrap(b.address, 40)) }}</div>
                <div v-if="b.reg_no">Company Registration No.: {{ b.reg_no }}</div>
                <div class="pawattn">
                  <span>Attn:</span><i style="grid-column: 2 / -1">{{ b.attn }}</i>
                  <span>Email:</span><i>{{ b.email }}</i><span>Tel:</span><i>{{ b.tel }}</i>
                </div>
              </div>
              <div class="pawmeta">
                <div class="pawnums">
                  <span>DATE</span><span>INVOICE #</span><span>DUE DATE ({{ pct }}%)</span>
                  <div><span>{{ day(v.date) }}</span><span>{{ v.no }}</span><span>{{ day(v.deposit_due) }}</span></div>
                </div>
                <div class="pawports">
                  <div>Port of Loading: {{ car.loading_port }}</div>
                  <div>Port of Discharge: {{ car.discharge_port }}</div>
                  <div>Shipping Term: {{ car.ship_term }}</div>
                </div>
              </div>
            </div>

            <table class="pawtable">
              <thead><tr><th>DESCRIPTION</th><th class="q">QTY</th><th class="a">TOTAL AMOUNT IN JPY</th></tr></thead>
              <tbody>
                <tr v-for="(r, i) in rows" :key="i"><td :class="{ strong: r.strong }">{{ r.text }}</td><td class="q">{{ i === 0 ? 1 : '' }}</td><td class="a">{{ i === 0 ? num(v.total) : '' }}</td></tr>
              </tbody>
              <tfoot><tr><td>{{ car.ship_term }} TOTAL AMOUNT (JPY)</td><td class="q">1</td><td class="a">JPY {{ num(v.total) }}</td></tr></tfoot>
            </table>
            <div class="pawbelow">{{ s.below_total }}</div>

            <div class="pawdep"><div><b>DEPOSIT PAYMENT DUE ({{ pct }}%)</b><span>DUE: {{ day(v.deposit_due) }}</span></div><strong>JPY {{ num(v.deposit) }}</strong></div>
            <div v-if="pct < 100" class="pawbal"><b>BALANCE {{ 100 - pct }}%: BEFORE VESSEL ARRIVAL IN {{ arrival }}</b><strong>JPY {{ num(Number(v.total) - Number(v.deposit)) }}</strong></div>

            <div class="pawmid">
              <div class="pawcol"><div class="pawband">TERMS &amp; CONDITIONS</div><div class="pawterms"><p v-for="(t, i) in terms" :key="i">{{ t }}</p></div></div>
              <div class="pawsign">
                <div class="pawsignco">{{ up(s.company_name) }}</div>
                <div class="pawline"><span class="pawsignname">{{ signName }}</span><img v-if="v.sign" :src="v.sign" alt="" /></div>
                <div>Authorized name / signature</div>
                <div class="pawdate"><span>Date</span><i>{{ day(v.date) }}</i></div>
              </div>
            </div>

            <div class="pawbank">
              <div class="pawcol">
                <div class="pawband">BANK INFORMATION</div>
                <div class="pawbanktext">
                  <div v-if="s.bank_name">BANK: {{ s.bank_name }}</div>
                  <div v-if="s.bank_account">ACCOUNT NUMBER: {{ s.bank_account }}<span v-if="s.bank_branch" style="margin-left: 14px">BRANCH CODE: {{ s.bank_branch }}</span></div>
                  <div v-if="s.bank_beneficiary">BENEFICIARY: {{ s.bank_beneficiary }}</div>
                  <div v-if="s.bank_swift">SWIFT CODE: {{ s.bank_swift }}</div>
                  <div v-if="s.bank_address" class="pawaddr">{{ wrap(s.bank_address, 52, 'BANK ADDRESS: ') }}</div>
                  <div v-if="s.beneficiary_address" class="pawaddr">{{ wrap(s.beneficiary_address, 52, 'BENEFICIARY ADDRESS: ') }}</div>
                </div>
              </div>
            </div>

            <div class="pawfoot"><span>{{ up(s.company_name) }}</span><span>PAGE: 1</span></div>
          </div>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
// The Japan company invoice (one CIF total), laid out as the company's own A4 sheet. Only this prints.
const props = defineProps<{ orderId: string }>()
defineEmits<{ close: [] }>()
const db = useDb()
const v = ref<any>(null), err = ref(''), zoom = ref(1), shrink = ref(1), sheet = ref<HTMLElement | null>(null)
const s = computed(() => v.value?.seller || {}), b = computed(() => v.value?.buyer || {}), car = computed(() => v.value?.car || {})
const pct = computed(() => Number(v.value?.deposit_pct) || 0)
const MON = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC']
const parts = (d?: string) => (d ? d.slice(0, 10).split('-').map(Number) : null)
const day = (d?: string) => { const p = parts(d); return p ? `${p[2]} ${MON[p[1]! - 1]} ${p[0]}` : '' }
const longDay = (d?: string) => (d ? new Date(d.slice(0, 10) + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' }) : '')
const num = (n: unknown) => Math.round(Number(n) || 0).toLocaleString('en-US')
const withCommas = (x: unknown) => (/^\d+$/.test(String(x || '')) ? Number(x).toLocaleString('en-US') : String(x || ''))
// the vehicle lines; an unknown detail has no line, and the box keeps the sheet's height
const rows = computed(() => {
  const c = car.value
  const engine = [c.engine_cc ? `${withCommas(c.engine_cc)} cc` : '', c.fuel].filter(Boolean).join(' / ')
  const list = ([
    [`USED ${c.make || ''}`.trim()], [c.model && `MODEL: ${c.model}`], [c.grade && `GRADE: ${c.grade}`], [c.first_reg && `FIRST REGISTRATION: ${c.first_reg}`],
    [c.chassis && `CHASSIS NUMBER: ${c.chassis}`, true], [c.engine_no && `ENGINE NUMBER: ${c.engine_no}`], [c.model_code && `MODEL CODE: ${c.model_code}`], [engine && `ENGINE SIZE / FUEL: ${engine}`],
    [(c.color || c.color_code) && `COLOR: ${[c.color, c.color_code].filter(Boolean).join(' / ')}`], [c.mileage_km && `MILEAGE (AT AUCTION): ${withCommas(c.mileage_km)} km`], [c.seats && `SEATS: ${c.seats}`],
  ] as [string, boolean?][]).filter((x) => x[0]).map((x) => ({ text: x[0], strong: !!x[1] }))
  while (list.length < 12) list.push({ text: '', strong: false })
  return list
})
const terms = computed(() => {
  const x = v.value
  if (!x) return []
  const days = Math.round((Date.parse(x.deposit_due) - Date.parse(x.date)) / 86400000)
  const fill: Record<string, string> = { deposit_pct: String(pct.value), balance_pct: String(100 - pct.value), deposit_days: Number.isFinite(days) ? String(days) : '', deposit_due: longDay(x.deposit_due), invoice_no: x.no, email: s.value.email || '' }
  return String(s.value.terms || '').replace(/\{(\w+)\}/g, (m, k) => fill[k] ?? m).split('\n').filter((t) => t.trim())
})
const up = (x: unknown) => String(x || '').toUpperCase()
// an address on lines like the company's own sheet: after a comma, as many parts on a line as fit the width; lines typed by hand are kept
const wrap = (text: unknown, limit: number, prefix = '') => {
  const src = String(text || '').trim()
  if (!src) return ''
  if (src.includes('\n')) return prefix + src
  const lines: string[] = []
  for (const seg of (prefix + src).split(/(?<=,)\s+/)) {
    if (lines.length && (lines[lines.length - 1] + ' ' + seg).length <= limit) lines[lines.length - 1] += ' ' + seg
    else lines.push(seg)
  }
  return lines.join('\n')
}
const arrival = computed(() => up(String(car.value.discharge_port || '').split(',').pop()?.trim() || 'MALAYSIA'))
const signName = computed(() => s.value.sign_name ?? 'Masaki Matsuura')
const fit = () => { zoom.value = Math.min(1, (document.documentElement.clientWidth - 20) / 794) }
onMounted(async () => {
  fit(); window.addEventListener('resize', fit); document.body.classList.add('paw-print')
  const { data, error } = await db.rpc('money_inv_view', { p_id: props.orderId })
  if (error) err.value = omMissing(error) ? 'The new invoice is not switched on yet (supabase/migrations/82_japan_invoice.sql).' : error.message
  else {
    v.value = data
    await nextTick()
    // a long address or longer terms: the sheet is made a little smaller so it stays on one page
    const h = sheet.value?.offsetHeight || 0
    if (h > 1119) shrink.value = Math.max(0.8, Math.floor((1118 / h) * 1000) / 1000)
  }
})
onBeforeUnmount(() => { window.removeEventListener('resize', fit); document.body.classList.remove('paw-print') })
function print() {
  // the page title is the file name a browser suggests for "save as PDF"
  const was = document.title
  document.title = `PAW-J_Invoice_${v.value.no}_${String(b.value.company || '').replace(/[^\w]+/g, '_').replace(/^_|_$/g, '')}`
  window.print()
  document.title = was
}
</script>

<style>
/* not scoped: the sheet is moved to <body>. Every rule starts with .paw so nothing else changes */
.pawover { grid-template-columns: minmax(0, 1fr); }
.pawwrap { width: 100%; max-width: 794px; }
.pawbar { display: flex; gap: 8px; margin-bottom: 10px; flex-wrap: wrap; }
.pawbar .pawclose { background: #eee; color: #111; border-color: #ddd; }
.paw { position: relative; width: 794px; margin: 0 auto; box-sizing: border-box; padding: 28px 43px 20px; background: #fff; color: #111; font: 11px/1.45 Helvetica, Arial, 'Liberation Sans', sans-serif; display: flex; flex-direction: column; text-align: left; overflow-wrap: anywhere; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
.paw div, .paw span, .paw i, .paw b, .paw strong, .paw p, .paw td, .paw th { color: inherit; }
.paw i { font-style: normal; }
.pawvoid { position: absolute; top: 420px; left: 0; right: 0; text-align: center; font-size: 96px; font-weight: 700; color: rgba(198, 40, 40, .2) !important; transform: rotate(-24deg); pointer-events: none; }
.pawhead { display: grid; grid-template-columns: 90px minmax(0, 1fr) auto; gap: 12px; align-items: start; min-height: 104px; }
.pawlogo { width: 90px; height: 96px; display: flex; align-items: center; justify-content: center; margin-left: -8px; }
.pawlogo img { max-width: 90px; max-height: 96px; }
.pawco { padding-top: 12px; font-size: 10.5px; line-height: 1.55; }
.pawname { font-size: 14.5px; font-weight: 700; margin-bottom: 6px; }
.pawaddr { white-space: pre-line; }
.pawco .pawaddr { margin-bottom: 3px; }
.pawtitle { font-size: 31px; font-weight: 700; padding-top: 24px; line-height: 1.2; }
.pawtop { display: grid; grid-template-columns: 388px minmax(0, 1fr); gap: 19px; margin-top: 18px; }
.pawband { background: #555 !important; color: #fff !important; font-weight: 700; font-size: 12px; padding: 0 9px; line-height: 21px; }
.pawbuyer { font-size: 13.5px; font-weight: 700; margin: 9px 0 3px; padding-left: 2px; }
.pawbill > .pawaddr, .pawbill > div:not([class]) { padding-left: 2px; line-height: 17px; }
.pawattn { display: grid; grid-template-columns: 54px minmax(0, 1fr) 24px minmax(0, .75fr); column-gap: 4px; row-gap: 2px; margin: 3px 0 0 2px; font-size: 10px; }
.pawattn i { border-bottom: 1px solid #888; min-height: 15px; }
.pawnums { display: grid; grid-template-columns: minmax(0, 1fr) 179px; column-gap: 10px; grid-auto-rows: 21.5px; align-items: center; justify-items: end; }
.pawnums > span { grid-column: 1; }
.pawnums > div { grid-column: 2; grid-row: 1 / span 3; border: 1px solid #888; width: 100%; height: 100%; box-sizing: border-box; display: grid; grid-auto-rows: 1fr; align-items: center; justify-items: end; padding: 0 9px; }
.pawports { margin-top: 12px; padding-left: 18px; line-height: 17.5px; }
.pawtable { width: 100%; border-collapse: collapse; table-layout: fixed; margin-top: 7px; border: 1px solid #555; }
.pawtable th { background: #555 !important; color: #fff !important; font-size: 12px; text-align: left; padding: 0 8px; height: 21px; }
.pawtable td { padding: 0 4px; height: 18.7px; line-height: 15px; }
.pawtable .q { width: 70px; text-align: center; border-left: 1px solid #888; }
.pawtable .a { width: 211px; text-align: right; border-left: 1px solid #888; padding-right: 7px; }
.pawtable th.q, .pawtable th.a { border-left: 0; }
.pawtable th.a { text-align: center; }
.pawtable tbody tr:nth-child(odd) td { background: #efefef !important; }
.pawtable tbody tr:first-child .a { font-size: 12.5px; }
.pawtable td.strong { font-weight: 700; }
.pawtable tfoot td { border-top: 1px solid #555; height: 21px; font-weight: 700; font-size: 11.5px; }
.pawtable tfoot .q { font-weight: 400; }
.pawtable tfoot .a { font-size: 14px; }
.pawbelow { margin: 6px 0 0 2px; min-height: 16px; }
.pawdep { display: flex; justify-content: space-between; align-items: center; gap: 12px; border: 2px solid #c62828; background: #fdf3f3 !important; padding: 3px 9px 4px; margin-top: 6px; }
.pawdep b { display: block; font-size: 12px; }
.pawdep span { display: block; color: #c62828 !important; font-weight: 700; }
.pawdep strong { font-size: 21px; white-space: nowrap; }
.pawbal b { font-size: 11px; }
.pawbal { display: flex; justify-content: space-between; align-items: center; margin-top: 6px; padding: 0 6px 0 2px; font-size: 10.5px; }
.pawbal strong { font-size: 14px; }
.pawmid { display: grid; grid-template-columns: 442px minmax(0, 1fr); gap: 32px; margin-top: 16px; }
.pawterms { padding: 6px 5px 0; font-size: 10px; line-height: 12.9px; }
.paw .pawterms p { margin: 0 0 2px; padding: 0; }
.pawsign { padding-top: 40px; }
.pawsignco { font-size: 13px; line-height: 18px; }
.pawsignname { position: absolute; left: 0; right: 0; bottom: 4px; text-align: center; font-size: 12px; line-height: 15px; }
.pawline { position: relative; height: 46px; border-bottom: 1px solid #888; margin-bottom: 6px; }
.pawline img { position: absolute; left: 52px; bottom: -20px; width: 172px; height: auto; max-height: 106px; object-fit: contain; }
.pawdate { display: grid; grid-template-columns: 43px minmax(0, 1fr); margin-top: 16px; align-items: end; }
.pawdate i { border-bottom: 1px solid #888; padding-left: 16px; font-size: 13px; }
.pawbank { margin-top: auto; padding-top: 14px; }
.pawbank .pawcol { width: 442px; }
.pawbanktext { padding: 7px 5px 0; font-size: 9.7px; line-height: 13.2px; }
.pawbanktext .pawaddr { white-space: pre; }
.pawfoot { display: flex; justify-content: space-between; border-top: 1px solid #888; margin-top: 11px; padding-top: 5px; font-size: 9.5px; }
@page paw { size: A4 portrait; margin: 0; }
@media print {
  body.paw-print { page: paw; margin: 0 !important; }
  body > .pawover .pawwrap { max-width: none; }
  body > .pawover .pawfit { zoom: 1 !important; }
}
</style>
