<template>
  <div class="grid money">
    <div v-if="err" class="err" role="alert">{{ err }}</div>
    <!-- what the dealer is charged -->
    <div class="card" :aria-label="t('Charges to the dealer', 'ディーラー請求内容')">
      <h2>{{ t('Charges to the dealer', 'ディーラー請求内容') }}</h2>
      <div class="grid2">
        <label class="f">{{ t('CIF and shipping (¥)', 'CIF・船積費用 (¥)') }}<NumInput v-model="c.cif_charge_jpy" :disabled="bidFieldsLocked" /></label>
        <label class="f">{{ t('Inland transport (¥)', '陸送費 (¥)') }}<NumInput v-model="c.inland_charge_jpy" /></label>
        <label class="f">{{ t('Our body mark-up (¥)', '車両本体の上乗せ (¥)') }}<NumInput v-model="c.body_markup_jpy" /></label>
        <label class="f">{{ t('Discount given (¥)', '値引き (¥)') }}<NumInput v-model="c.giveback_jpy" :disabled="bidFieldsLocked" /></label>
      </div>
      <label v-if="file.sees_won_price" class="row small" style="justify-content: flex-start; gap: 8px; margin-top: 10px"><input v-model="c.body_on_top" type="checkbox" style="width: auto; height: auto" /> {{ t('Charge the body mark-up on top of the winning price', '落札価格に上乗せ分を加算して請求する') }}</label>
      <p v-if="cifHint" class="small muted" style="margin: 8px 0 0">{{ cifHint }}</p>
      <p class="muted small" style="margin-top: 8px">
        <template v-if="bill.allIn">{{ t('The offer includes CIF and the winning price is hidden: the dealer pays the offer only. CIF and inland are kept here for the maximum bid.', 'CIF込みの上限額で落札価格は非開示のため、請求は上限額のみです。CIFと陸送費は入札上限の計算に使います。') }}</template>
        <template v-else-if="file.sees_won_price">{{ t('The dealer pays the winning price, CIF and inland. The mark-up only when ticked.', '請求は落札価格+CIF+陸送費です。上乗せはチェックした場合のみ。') }}</template>
        <template v-else>{{ t('The mark-up is inside the dealer’s offer. CIF and inland are charged on top.', '上乗せは上限額に含まれます。CIFと陸送費は別途請求します。') }}</template>
        <template v-if="file.bid_id && !isStaff"> {{ t('CIF and discount come from the bid: the Malaysia office changes them.', 'CIFと値引きは入札データの項目です。マレーシア側で変更します。') }}</template>
        <template v-else-if="file.bid_id && !bill.allIn && file.cif_charge_jpy == null"> {{ t('CIF empty: the invoice uses the CIF table.', 'CIF未入力の場合、請求書はCIF料金表を使います。') }}</template>
      </p>
      <div class="row wrap act"><button class="btn sm" :disabled="busy" @click="saveCharges">{{ t('Save charges', '請求内容を保存') }}</button><span v-if="msgC" class="okmsg">{{ msgC }}</span></div>

      <div style="margin-top: 14px">
        <div class="kv"><span>{{ bill.allIn ? t('Car, CIF and shipping included', '車両代(CIF込み)') : t('Car price', '車両代') }}</span><b>{{ yen(bill.carJpy) }}</b></div>
        <template v-if="!bill.allIn">
          <div class="kv"><span>{{ t('CIF and shipping', 'CIF・船積費用') }}</span><b>{{ bill.cifMissing ? t('not set', '未設定') : yen(bill.cifJpy) }}</b></div>
          <div v-if="bill.inlandJpy" class="kv"><span>{{ t('Inland transport', '陸送費') }}</span><b>{{ yen(bill.inlandJpy) }}</b></div>
          <div v-if="bill.bodyJpy" class="kv"><span>{{ t('Body mark-up', '車両本体の上乗せ') }}</span><b>{{ yen(bill.bodyJpy) }}</b></div>
        </template>
        <div v-if="bill.discountJpy" class="kv"><span>{{ t('Discount', '値引き') }}</span><b>{{ yen(-bill.discountJpy) }}</b></div>
        <div v-if="bill.adjusted" class="kv"><span>{{ t('Adjusted on the invoice', '請求書で調整') }}<template v-if="bill.calcJpy != null"> ({{ t('calculated', '計算額') }} {{ yen(bill.calcJpy) }})</template></span><b>{{ yen(Number(bill.totalJpy) - Number(bill.calcJpy ?? 0)) }}</b></div>
        <div class="kv total"><span>{{ file.result === 'won' ? t('Dealer pays', '請求合計') : t('Dealer pays if won', '落札時の請求額') }}</span><b>{{ yen(bill.totalJpy) }}</b></div>
        <div v-if="file.result === 'bidding'" class="kv"><span>{{ t('Most we can bid', '入札上限') }}</span><b>{{ yen(maxBid) }}</b></div>
      </div>

      <!-- the invoice -->
      <div v-if="invoice" style="margin-top: 12px">
        <NuxtLink v-if="isStaff" :to="`/money/${invoice.id}`" class="btn ghost sm link">{{ t('Open the invoice', '請求を開く') }} {{ invoice.invoice_no || invoice.no }}</NuxtLink>
        <div class="small muted" style="margin-top: 6px">{{ t('Invoice', '請求') }} {{ invoice.invoice_no || invoice.no }}: <b>{{ yen(invoice.total) }}</b><template v-if="!invoice.issued"> · {{ t('not issued yet', '未発行') }}</template></div>
        <div v-if="differs" class="err" style="margin-top: 6px">{{ t('The invoice total is different from the charges above. Changing the car file does not change an invoice already made.', '請求金額が上の内容と異なります。作成済みの請求はファイルを変更しても変わりません。') }}</div>
      </div>
      <template v-else-if="isStaff && file.result === 'won'">
        <label v-if="!file.bid_id && !file.ap_id" class="f" style="max-width: 220px">{{ t('Deposit agreed (%)', '合意した手付金 (%)') }}<NumInput v-model="depPct" decimal /></label>
        <div class="act"><button class="btn sm" :disabled="busy" @click="makeInvoice">{{ t('Make the invoice', '請求を作成') }}</button></div>
      </template>
      <p v-else-if="file.result === 'won'" class="muted small" style="margin-top: 10px">{{ t('The Malaysia office makes the invoice.', '請求はマレーシア側で作成します。') }}</p>
    </div>

    <!-- the result -->
    <div v-if="showResult" class="card" :aria-label="t('Result', '利益')">
      <h2>{{ t('Margin', '利益') }}</h2>
      <div class="kv"><span>{{ result.fromInvoice ? t('Dealer pays (invoice)', '請求額(請求書)') : t('Dealer pays (expected)', '請求額(見込み)') }}</span><b>{{ yen(result.receivedJpy) }}</b></div>
      <div class="kv"><span>{{ t('Our cost', '当社の費用') }}</span><b>{{ yen(result.costJpy) }}</b></div>
      <div v-if="result.lostJpy" class="kv sub2"><span>{{ t('including refunds that will not return', 'うち戻らない還付金') }}</span><b>{{ yen(result.lostJpy) }}</b></div>
      <div class="kv total"><span>{{ t('Margin before commission', 'コミッション控除前利益') }}</span><b :class="tone(result.marginJpy)">{{ yen(result.marginJpy) }}</b></div>
      <div v-if="result.marginJpy != null && rate > 0 && result.finalJpy == null" class="kv"><span>{{ t('In RM at today’s rate', '本日レートのRM換算') }}</span><b>{{ rm(result.marginJpy * rate) }}</b></div>

      <!-- sales commission: only an admin, or this car's own salesperson, is told -->
      <div v-if="calc" :aria-label="t('Sales commission', '営業コミッション')">
        <template v-if="commissionJpy != null">
          <template v-if="!approval">
            <div v-for="p in parts" :key="p.label" class="kv sub2"><span>{{ p.label }}</span><b>{{ yen(p.jpy) }}</b></div>
          </template>
          <div class="kv"><span>{{ t('Sales commission', '営業コミッション') }} <span class="chip" :class="approval ? 'ok' : 'warn'">{{ approval?.paid_on ? t('paid ', '支払済 ') + approval.paid_on : approval ? t('approved', '承認済') : t('not approved yet', '未承認') }}</span></span><b>{{ yen(commissionJpy) }}</b></div>
          <div class="kv total"><span>{{ t('Final margin', '最終利益') }}</span><b :class="tone(result.finalJpy)">{{ yen(result.finalJpy) }}</b></div>
          <div v-if="result.finalJpy != null && rate > 0" class="kv"><span>{{ t('In RM at today’s rate', '本日レートのRM換算') }}</span><b>{{ rm(result.finalJpy * rate) }}</b></div>
          <p v-if="approval && calc.ok && Number(approval.amount_jpy) !== calc.total" class="err" style="margin: 8px 0 0">{{ t(`The car has changed since approval: today it would be ${yen(calc.total)}. The approved amount stays until the approval is taken back.`, `承認後に内容が変わりました。現在の計算では${yen(calc.total)}です。承認を取り消すまで承認額が適用されます。`) }}</p>
        </template>
        <p v-else class="small" style="color: var(--warn); margin: 8px 0 0">{{ t('Commission cannot be worked out yet: ', 'コミッションはまだ計算できません: ') }}{{ calc.why.map(why).join(t(', ', '、')) }}</p>
      </div>

      <div v-if="result.waitingJpy" class="kv"><span>{{ t('Refunds still waiting (not a cost)', '還付待ち(費用に含まない)') }}</span><b>{{ yen(result.waitingJpy) }}</b></div>
      <p class="muted small" style="margin: 8px 0 0">
        <template v-if="result.marginJpy == null">{{ t('Set the CIF charge to see the margin.', 'CIFを入力すると利益が表示されます。') }} </template>
        <template v-if="result.estimates">{{ t(`${result.estimates} cost(s) are still estimates.`, `概算の費用が${result.estimates}件あります。`) }} </template>
        {{ t('Saved costs only.', '保存済みの費用で計算しています。') }}
        <NuxtLink v-if="isAdmin" to="/japan/boss" class="ac">{{ t('Approve in the boss view', '経営ビューで承認') }}</NuxtLink>
      </p>
    </div>
  </div>
</template>

<script setup lang="ts">
import { dealerBill, carMaxBidJpy, carResult, cifGuide } from '@aim/core'

const props = defineProps<{ file: any }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { isStaff, isAdmin } = useAuth()
const { t, yen, why, rm } = useJp()
const { rate, loadRate } = useRate()

const saved = ref<any[]>([]), invoice = ref<any>(null)
const busy = ref(false), msgC = ref(''), depPct = ref<number | null>(null)
const c = reactive<any>({ cif_charge_jpy: null, inland_charge_jpy: null, body_markup_jpy: null, giveback_jpy: null, body_on_top: false })
const err = ref('')
const bidFieldsLocked = computed(() => !!props.file.bid_id && !isStaff.value)
const bill = computed(() => dealerBill(props.file))
const maxBid = computed(() => carMaxBidJpy(props.file))

const num = (v: unknown) => (v == null || v === '' ? null : Number(v))
function resetCharges() {
  const f = props.file
  Object.assign(c, { cif_charge_jpy: num(f.cif_charge_jpy), inland_charge_jpy: num(f.inland_charge_jpy), body_markup_jpy: num(f.body_markup_jpy), giveback_jpy: Number(f.giveback_jpy) || null, body_on_top: !!f.body_on_top })
  if (depPct.value == null && f.deposit_jpy != null && Number(f.offer_jpy) > 0) depPct.value = Math.round((Number(f.deposit_jpy) / Number(f.offer_jpy)) * 1000) / 10
}

let uid = 0
const toLine = (r: any) => ({ uid: ++uid, id: r.id, item_key: r.item_key, label: r.label, amount: Number(r.amount_jpy), was: Number(r.amount_jpy), refundable: Number(r.refundable_jpy) || null, status: r.status, party: r.party || '', refund_status: r.refund_status || 'waiting', refund_expected: r.refund_expected, refund_received: r.refund_received })

async function saveCharges() {
  busy.value = true; err.value = ''; msgC.value = ''
  try {
    const f = props.file
    const own: Record<string, unknown> = { inland_charge_jpy: c.inland_charge_jpy, body_markup_jpy: c.body_markup_jpy, body_on_top: !!c.body_on_top }
    if (!f.bid_id) Object.assign(own, { cif_charge_jpy: c.cif_charge_jpy, giveback_jpy: Number(c.giveback_jpy) || 0 })
    else if (isStaff.value && (c.cif_charge_jpy !== num(f.cif_charge_jpy) || (Number(c.giveback_jpy) || 0) !== (Number(f.giveback_jpy) || 0))) {
      const b = await db.from('bids').update({ fixed_charge_jpy: c.cif_charge_jpy, giveback_jpy: Number(c.giveback_jpy) || 0 }).eq('id', f.bid_id)
      if (b.error) throw b.error
    }
    const r = await db.from('car_files').update(own).eq('id', f.id)
    if (r.error) throw r.error
    msgC.value = t('Saved', '保存しました'); emit('changed'); await loadCommission()
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}

// ── the margin: what is saved, not what is being typed ──
const comm = ref<any>(null)
const calc = computed(() => (props.file.result === 'won' ? comm.value?.calc || null : null))
const approval = computed(() => comm.value?.approval || null)
const commissionJpy = computed<number | null>(() => (approval.value ? Number(approval.value.amount_jpy) : calc.value?.ok ? Number(calc.value.total) : null))
const result = computed(() => carResult(props.file, saved.value.map((l) => ({ amountJpy: l.amount, refundableJpy: l.refundable || 0, refundStatus: l.refund_status, confirmed: l.status === 'confirmed' })), invoice.value, calc.value ? commissionJpy.value : null))
const parts = computed(() => {
  const c2 = calc.value
  if (!c2) return []
  return [
    { label: t(`on our body mark-up ${yen(c2.body_markup)}`, `車両上乗せ分 ${yen(c2.body_markup)}`), jpy: c2.body },
    { label: t(`on the CIF mark-up ${yen(c2.cif_markup)}`, `CIF上乗せ分 ${yen(c2.cif_markup)}`), jpy: c2.cif },
    { label: t(`on the inland mark-up ${yen(c2.inland_markup)}`, `陸送上乗せ分 ${yen(c2.inland_markup)}`), jpy: c2.inland },
    { label: t('fixed amount per car', '1台あたり定額'), jpy: c2.extra },
    ...(c2.kept_counts ? [{ label: t(`on the kept difference ${yen(c2.kept)}`, `差額分 ${yen(c2.kept)}`), jpy: c2.kept_com }] : []),
  ]
})
const tone = (v: number | null) => (v == null ? '' : v >= 0 ? 'up' : 'down')

// ── the CIF guideline and what was confirmed for this dealer ──
const guideRows = ref<any[]>([]), dealerCif = ref<number | null>(null)
const cifHint = computed(() => {
  const g = cifGuide(guideRows.value, Number(props.file.result === 'won' && props.file.sees_won_price ? props.file.won_price_jpy : props.file.offer_jpy) || null)
  return [g ? t('CIF guideline ', 'CIF目安 ') + yen(g.jpy) + (g.pct != null ? ` (${g.pct}%)` : '') : '',
    dealerCif.value != null ? t('confirmed for this dealer ', 'このディーラーの確定額 ') + yen(dealerCif.value) : ''].filter(Boolean).join(' · ')
})
const showResult = computed(() => props.file.result === 'won' || (props.file.result !== 'bidding' && saved.value.length > 0))
const differs = computed(() => !!invoice.value && invoice.value.status === 'open' && props.file.result === 'won' && bill.value.totalJpy != null && Number(invoice.value.total) !== bill.value.totalJpy)
async function loadCommission() {
  const r = await db.rpc('jp_comm_for', { p_file: props.file.id })
  comm.value = r.error ? null : r.data || null      // before database update 94 there is nothing to show
}
async function loadCif() {
  const [g, d] = await Promise.all([db.from('cif_rates').select('from_jpy,to_jpy,mode,value,active').order('from_jpy'),
    props.file.ap_id ? db.from('dealer_cif').select('cif_jpy').eq('ap_id', props.file.ap_id).maybeSingle() : Promise.resolve({ data: null })])
  guideRows.value = (g.data || []) as any[]; dealerCif.value = (d.data as any)?.cif_jpy == null ? null : Number((d.data as any).cif_jpy)
}

async function makeInvoice() {
  err.value = ''
  const hand = !props.file.bid_id && !props.file.ap_id
  if (hand && (depPct.value == null || depPct.value < 0 || depPct.value > 100)) { err.value = t('Enter the deposit % agreed with this dealer (0 to 100)', '合意した手付金の割合を入力してください(0〜100)'); return }
  busy.value = true
  const { data, error } = await db.rpc('money_order_from_file', { p_file: props.file.id, p_deposit_pct: hand ? depPct.value : null })
  busy.value = false
  if (error) { err.value = error.message; return }
  await navigateTo(`/money/${data}`)
}

async function loadCosts() {
  const r = await db.from('order_costs').select('*').eq('file_id', props.file.id).order('updated_at')
  if (r.error) { err.value = r.error.message; return }
  saved.value = (r.data || []).map(toLine)
}
async function loadInvoice() {
  const r = await db.rpc('car_file_invoice', { p_file: props.file.id })
  if (r.error) err.value = r.error.message
  invoice.value = r.data || null
}
// only when what is saved changes: another save on the page must not wipe what is being typed here
watch(() => JSON.stringify(['cif_charge_jpy', 'inland_charge_jpy', 'body_markup_jpy', 'giveback_jpy', 'body_on_top', 'export_port'].map((k) => props.file[k])), resetCharges)
watch(() => JSON.stringify(['result', 'won_price_jpy', 'offer_jpy', 'deal_basis', 'sees_won_price', 'salesperson_id'].map((k) => props.file[k])), loadCommission)
onMounted(async () => {
  err.value = ''; resetCharges()
  loadRate().catch(() => {})
  await Promise.all([loadCosts(), loadInvoice(), loadCommission(), loadCif()])
})
</script>

<style scoped>
.money { grid-template-columns: minmax(0, 1fr); }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-top: 12px; }
.grid2 .f { margin-top: 0; }
.kv { display: flex; justify-content: space-between; gap: 12px; padding: 7px 0; border-bottom: 1px solid var(--line); }
.kv b { text-align: right; }
.kv.total { border-top: 2px solid var(--tx); }
.kv.sub2 { font-size: 12px; color: var(--mu); }
.act { gap: 8px; margin-top: 12px; justify-content: flex-start; align-items: center; }
.link { display: inline-flex; align-items: center; }
.up { color: var(--ok); } .down { color: var(--bad); }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } }
</style>
