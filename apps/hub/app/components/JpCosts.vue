<template>
  <div class="grid">
    <div v-if="err" class="err" role="alert">{{ err }}</div>

    <div class="sum">
      <div class="tile"><small>{{ t('Total we pay', '当社の支払総額') }}</small><b>{{ yen(total) }}</b></div>
      <div class="tile"><small>{{ t('Refundable later', '還付予定') }}</small><b :style="{ color: refundable ? 'var(--warn)' : '' }">{{ yen(refundable) }}</b></div>
      <div class="tile"><small>{{ t('Real cost (after refunds)', '実質費用(還付後)') }}</small><b>{{ yen(total - refundable) }}</b></div>
      <div class="tile"><small>{{ t('Still to pay', '未払い') }}</small><b :style="{ color: toPay ? 'var(--bad)' : '' }">{{ yen(toPay) }}</b></div>
    </div>

    <div class="card" :aria-label="t('Our costs', '当社の費用')">
      <div class="row wrap head">
        <h2 style="margin: 0">{{ t('Our costs', '当社の費用') }}</h2>
        <span class="grow" />
        <button type="button" class="btn sm ghost" :disabled="busy" @click="fill">{{ busy ? t('Saving ...', '保存中 ...') : t('Fill from the rates', '料金表から入力') }}</button>
        <NuxtLink v-if="can('payables')" :to="'/payables/new?car=' + file.id" class="btn sm">{{ t('+ Key in purchase invoice', '+ 仕入請求書を入力') }}</NuxtLink>
      </div>
      <p v-if="msg" class="okmsg" role="status">{{ msg }}</p>

      <table class="t">
        <thead><tr>
          <th>{{ t('Cost', '費目') }}</th><th>{{ t('Paid to', '支払先') }}</th><th class="r">{{ t('Amount', '金額') }}</th><th>{{ t('Comes back', '還付') }}</th>
          <th>{{ t('Payment', '支払') }}</th><th>{{ t('Invoice', '請求書') }}</th>
        </tr></thead>
        <tbody>
          <template v-for="g in groups" :key="g.key">
            <tr class="group"><td colspan="6">{{ g.label }}</td></tr>
            <tr v-if="g.key === 'car' && carPrice" class="cost">
              <td class="name"><b>{{ t('Car price (winning price)', '車両代(落札価格)') }}</b></td>
              <td :data-l="t('Paid to', '支払先')">{{ carInvoice?.venue || file.auction_house || '—' }}</td>
              <td class="r" :data-l="t('Amount', '金額')">{{ yen(carPrice) }}</td>
              <td :data-l="t('Comes back', '還付')"><span class="muted">—</span></td>
              <td :data-l="t('Payment', '支払')">
                <span v-if="file.auction_paid_on"><span class="cstpill">{{ t('Paid', '支払済') }}</span><small>{{ day(file.auction_paid_on) }}</small></span>
                <span v-else><span class="cstpill bad">{{ t('Not paid', '未払い') }}</span><small v-if="carDue">{{ t('Due', '期限') }} {{ day(carDue) }}</small></span>
              </td>
              <td :data-l="t('Invoice', '請求書')">
                <span v-if="carInvoice"><button v-if="carInvoice.file_path" type="button" class="cstlink" @click="openFile(carInvoice.file_path)">{{ t('View invoice', '請求書を見る') }}</button><small><NuxtLink :to="'/payables/' + carInvoice.invoice" class="muted">{{ carInvoice.no }} · {{ carInvoice.venue }}</NuxtLink></small></span>
                <span v-else class="muted small">{{ t('No purchase invoice yet', '仕入請求書は未入力') }}</span>
              </td>
            </tr>
            <tr v-for="l in g.lines" :key="l.id" class="cost">
              <td class="name"><b>{{ item(l.item_key, l.label) }}</b><small v-if="l.status === 'estimate'">{{ t('Estimate', '概算') }}</small></td>
              <td :data-l="t('Paid to', '支払先')">{{ l.party || '—' }}</td>
              <td class="r" :data-l="t('Amount', '金額')">{{ yen(l.amount) }}</td>
              <td :data-l="t('Comes back', '還付')">
                <span v-if="l.refundable"><b :class="l.refund_status === 'returned' ? 'good' : l.refund_status === 'lost' ? 'muted' : 'warnc'">{{ yen(l.refundable) }}</b>
                  <small>{{ l.refund_status === 'returned' ? t('Came back', '還付済み') + (l.refund_received ? ' ' + day(l.refund_received) : '') : l.refund_status === 'lost' ? t('Will not come back', '戻らない') : t('Waiting', '還付待ち') }}</small><small v-if="l.refund_status === 'returned' && l.amount > l.refundable" class="cstloss">{{ t('Loss', '損失') }} {{ yen(l.amount - l.refundable) }}</small></span>
                <span v-else class="muted">—</span>
              </td>
              <td :data-l="t('Payment', '支払')">
                <span v-if="l.paid"><span class="cstpill">{{ t('Paid', '支払済') }}</span><small>{{ day(l.paid) }}</small></span>
                <span v-else-if="l.due"><span class="cstpill bad">{{ t('Not paid', '未払い') }}</span><small>{{ t('Due', '期限') }} {{ day(l.due) }}</small></span>
                <span v-else class="muted">—</span>
              </td>
              <td :data-l="t('Invoice', '請求書')">
                <span v-if="invoiceOf(l)"><button v-if="invoiceOf(l).file_path" type="button" class="cstlink" @click="openFile(invoiceOf(l).file_path)">{{ t('View invoice', '請求書を見る') }}</button><small><NuxtLink :to="'/payables/' + invoiceOf(l).invoice" class="muted">{{ invoiceOf(l).no }} · {{ invoiceOf(l).venue }}</NuxtLink></small></span>
                <span v-else-if="l.pay_line_id" class="muted small">{{ t('From a purchase invoice', '仕入請求書より') }}</span>
                <span v-else-if="l.pay_payment_id" class="muted small">{{ t('From the payment', '支払より') }}</span>
                <span v-else class="cstold"><span class="cstpill">{{ l.status === 'estimate' ? t('From the rates', '料金表') : t('From Excel', 'Excel') }}</span><button type="button" class="cstlink cstrm" :disabled="busy" :aria-label="t('Remove', '削除') + ' ' + item(l.item_key, l.label)" @click="remove(l)">{{ t('Remove', '削除') }}</button></span>
                <button v-for="x in filesOf(l.id)" :key="x.id" type="button" class="cstlink cstfile" @click="openFile(x.path)">{{ x.name }}</button>
              </td>
            </tr>
          </template>
          <tr v-if="!lines.length && !carPrice"><td colspan="6" class="muted" style="padding: 14px 8px">{{ t('No costs yet. Key in the purchase invoice, or fill estimates from the rates.', '費用はまだありません。仕入請求書を入力するか、料金表から概算を入れてください。') }}</td></tr>
        </tbody>
      </table>

      <p class="legend small muted">{{ t('Nothing is typed here. Payment turns to Paid when it is matched on Bank reconciliation. “Comes back” is updated on the Refunds page. A purchase invoice replaces the estimate or Excel line of the same cost.', 'ここでは入力しません。銀行照合で「支払済」になります。還付は還付ページで更新します。仕入請求書を入力すると、同じ費目の概算・Excelの行は置き換わります。') }}</p>
    </div>
  </div>
</template>

<script setup lang="ts">
// The car's costs, to look at: they are keyed on the purchase invoice, paid on Payments and matched on Bank reconciliation
import { pickRate, exportEstimate, type Rate } from '@aim/core'
import { omDay } from '../../../../packages/base/app/utils/orderMoney'
import { payFileOpen } from '../../../../packages/base/app/utils/payFile'

const props = defineProps<{ file: any }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t, item, yen, today: todayFn } = useJp()
const { can } = useAccess()
const today = todayFn()

const lines = ref<any[]>([]), items = ref<any[]>([]), rates = ref<Rate[]>([]), costFiles = ref<any[]>([]), invoices = ref<any[]>([])
const busy = ref(false), msg = ref(''), err = ref('')

const dstr = (v: unknown) => (v ? String(v).slice(0, 10) : '')
const day = (v: unknown) => omDay(dstr(v))
const toLine = (r: any) => ({
  id: r.id, item_key: r.item_key, label: r.label, amount: Number(r.amount_jpy), refundable: Number(r.refundable_jpy) || 0, status: r.status, party: r.party || '',
  refund_status: r.refund_status || 'waiting', refund_received: dstr(r.refund_received), due: dstr(r.due_on), paid: dstr(r.paid_on), pay_line_id: r.pay_line_id || null, pay_payment_id: r.pay_payment_id || null,
})
const isRefundItem = (key: string | null) => items.value.find((i) => i.key === key)?.kind === 'refundable'
const invoiceOf = (l: any) => (l.pay_line_id ? invoices.value.find((x) => x.line === l.pay_line_id) : null)
const carInvoice = computed(() => invoices.value.find((x) => x.kind === 'car_price') || null)
const carDue = computed(() => dstr(props.file.auction_due) || dstr(carInvoice.value?.due))
const filesOf = (id: string) => costFiles.value.filter((x) => x.cost_id === id)
async function openFile(path: string) { err.value = ''; try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }

// ── grouped by when the cost happens, in the order the work happens ──
const GROUPS: { key: string; en: string; ja: string; keys: string[] }[] = [
  { key: 'car', en: 'Car and auction', ja: '車両・オークション', keys: ['auction_fee', 'sst', 'recycling', 'auto_tax', 'relisting'] },
  { key: 'inland', en: 'Inland and port', ja: '陸送・港', keys: ['land_transport', 'port_charges', 'deregistration', 'export_handling', 'customs_inspection', 'inspection_attendance', 'vessel_loading', 'radiation', 'accessories_transfer', 'plate_postage', 'handling'] },
  { key: 'ship', en: 'Shipping', ja: '海上輸送', keys: ['ocean_freight', 'insurance'] },
  { key: 'bank', en: 'Bank and documents', ja: '銀行・書類', keys: ['bank_my', 'bank_jp', 'document'] },
  { key: 'other', en: 'Other', ja: 'その他', keys: [] },
]
const groupOf = (l: any) => GROUPS.find((g) => g.keys.includes(l.item_key))?.key || 'other'
const rank = (l: any) => { const i = items.value.find((x) => x.key === l.item_key); return i ? Number(i.sort) : 999 }
const groups = computed(() => GROUPS.map((g) => ({
  key: g.key, label: t(g.en, g.ja),
  lines: lines.value.filter((l) => groupOf(l) === g.key).sort((a, b) => rank(a) - rank(b) || String(a.label).localeCompare(String(b.label))),
})).filter((g) => g.lines.length || (g.key === 'car' && carPrice.value)))

const carPrice = computed(() => (props.file.result === 'won' ? Number(props.file.won_price_jpy) || 0 : 0))
const total = computed(() => carPrice.value + lines.value.reduce((s, l) => s + l.amount, 0))
const refundable = computed(() => lines.value.reduce((s, l) => s + (l.refund_status === 'lost' ? 0 : l.refundable), 0))
const toPay = computed(() => (props.file.auction_paid_on ? 0 : carPrice.value) + lines.value.filter((l) => !l.paid && l.amount > 0).reduce((s, l) => s + l.amount, 0))

// ── estimates from the rates, saved as they are (the purchase invoice replaces them) ──
const port = computed(() => String(props.file.export_port || '') || null)
const quote = computed(() => exportEstimate(rates.value, props.file.auction_house || null, port.value, today))
const LOGISTICS = ['land_transport', 'port_charges']
const chosen = () => quote.value.companies[0]?.party || null
function rateFor(key: string) {
  const party = LOGISTICS.includes(key) ? chosen() : null
  if (LOGISTICS.includes(key) && !party) return null
  return pickRate(rates.value, key, props.file.auction_house || null, today, party, port.value)
}
/** Adds the usual costs that have a rate and are not on the car yet. A relisting fee is not added: it is charged only when a car is listed again. */
async function fill() {
  const have = new Set(lines.value.map((l) => l.item_key).filter(Boolean))
  // the Excel sheet's "Handling fee" paid to the auction house is the auction fee
  if (lines.value.some((l) => l.item_key === 'handling' && l.party.toLowerCase() === String(props.file.auction_house || '').toLowerCase())) have.add('auction_fee')
  const rows: any[] = []
  for (const i of items.value) {
    if (have.has(i.key) || i.kind === 'refundable' || i.key === 'relisting') continue
    const r = rateFor(i.key)
    if (!r) continue
    rows.push({ file_id: props.file.id, item_key: i.key, label: i.label, amount_jpy: Number(r.amount_jpy), refundable_jpy: isRefundItem(i.key) ? Number(r.amount_jpy) : 0, status: 'estimate', party: r.party || null })
  }
  err.value = ''; msg.value = ''
  if (!rows.length) { msg.value = t('The rates have nothing new for this car.', 'この車両に追加できる料金はありません。'); return }
  busy.value = true
  const { error } = await db.from('order_costs').insert(rows)
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(); msg.value = t(`${rows.length} estimate(s) added.`, `${rows.length}件の概算を追加しました。`); emit('changed')
}
// only a line with no invoice behind it can be removed here
async function remove(l: any) {
  if (!await askYes(t(`Remove “${l.label}” ${yen(l.amount)} from this car?`, 'この費用を削除しますか?'), { title: t('Remove cost', '費用を削除'), ok: t('Remove', '削除'), cancel: t('Keep', '残す'), danger: true })) return
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.from('order_costs').delete().eq('id', l.id).is('pay_line_id', null).is('pay_payment_id', null)
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(); emit('changed')
}

async function load() {
  const [c, i, r, v] = await Promise.all([db.from('order_costs').select('*').eq('file_id', props.file.id).order('updated_at'), db.from('cost_items').select('*').order('sort'), db.from('rate_card').select('*').limit(2000), db.rpc('jp_car_costs', { p_file: props.file.id })])
  const bad = c.error || i.error || r.error
  if (bad) { err.value = bad.message; return }
  items.value = i.data || []; rates.value = ((r.data || []) as any[]).map((x) => ({ ...x, amount_jpy: Number(x.amount_jpy) }))
  lines.value = (c.data || []).map(toLine)
  invoices.value = v.error ? [] : ((v.data as any[]) || [])      // before database file 156 the invoice links are not shown
  const ids = lines.value.map((l) => l.id)
  const f = ids.length ? await db.from('cost_files').select('*').in('cost_id', ids).order('created_at') : null
  costFiles.value = f && !f.error ? f.data || [] : []
}
onMounted(load)
</script>

<style scoped>
.cost small.cstloss { color: var(--bad); }
.grid { display: grid; gap: 14px; grid-template-columns: minmax(0, 1fr); }
.sum { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; }
.tile { background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 10px 14px; }
.tile small { color: var(--mu); display: block; } .tile b { font-size: 18px; }
.head { gap: 8px; margin-bottom: 8px; align-items: center; }
.t { width: 100%; border-collapse: collapse; }
.t th { text-align: left; color: var(--mu); font-weight: 500; font-size: 12px; padding: 8px 6px; border-bottom: 1px solid var(--line); white-space: nowrap; }
.t td { padding: 9px 6px; border-bottom: 1px solid var(--line); vertical-align: top; overflow-wrap: anywhere; }
.t .r { text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums; }
.t small { display: block; color: var(--mu); font-size: 12px; }
.group td { background: var(--s2); color: var(--mu); font-size: 11.5px; letter-spacing: .06em; text-transform: uppercase; padding: 6px 8px; }
.cstpill { display: inline-block; font-size: 12px; padding: 1px 8px; border-radius: 99px; border: 1px solid var(--line); color: var(--mu); white-space: nowrap; }
.cstpill.bad { color: var(--bad); border-color: var(--bad); }
.good { color: var(--ok); } .warnc { color: var(--warn); }
.cstlink { background: none; border: 0; padding: 0; cursor: pointer; font: inherit; font-weight: 600; color: var(--ac); text-decoration: underline; text-align: left; }
.cstold { display: inline-flex; gap: 10px; align-items: center; flex-wrap: wrap; }
.cstrm { color: var(--mu); font-weight: 400; font-size: 12px; }
.cstfile { display: block; font-size: 12px; font-weight: 400; }
.legend { margin: 12px 0 0; }
@media (max-width: 900px) {
  .sum { grid-template-columns: 1fr 1fr; }
  .t thead { display: none; }
  .t, .t tbody, .t tr, .t td { display: block; width: 100%; }
  .t tr.cost { background: var(--s2); border: 1px solid var(--line); border-radius: 12px; padding: 8px 12px; margin-bottom: 10px; }
  .t td { border: 0; padding: 4px 0; }
  .t tr.cost td[data-l] { display: flex; justify-content: space-between; gap: 12px; text-align: right; }
  .t tr.cost td[data-l]::before { content: attr(data-l); color: var(--mu); font-size: 12px; text-align: left; flex: none; }
  .t td .cstold { justify-content: flex-end; }
  .group td { border-radius: 8px; margin: 10px 0 6px; }
}
</style>
