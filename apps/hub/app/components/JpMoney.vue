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

    <!-- what it costs us -->
    <div class="card" :aria-label="t('Our costs', '当社の費用')">
      <h2>{{ t('Our costs', '当社の費用') }}</h2>
      <div class="kv"><span>{{ t('Winning price', '落札価格') }}</span><b>{{ yen(file.result === 'won' ? file.won_price_jpy : null) }}</b></div>
      <div v-for="(l, i) in lines" :key="l.uid" class="cost">
        <label class="f name">{{ t('Cost', '費目') }}<input :value="item(l.item_key, l.label)" :readonly="!!l.item_key" @input="l.label = ($event.target as HTMLInputElement).value" /></label>
        <label class="f">{{ t('Paid (¥)', '支払額 (¥)') }}<NumInput v-model="l.amount" negative @update:model-value="follow(l, $event)" /></label>
        <label class="f">{{ t('Comes back (¥)', '戻る額 (¥)') }}<NumInput v-model="l.refundable" /></label>
        <label class="f">{{ t('Status', '状態') }}<select v-model="l.status"><option value="estimate">{{ t('Estimate', '概算') }}</option><option value="confirmed">{{ t('Confirmed', '確定') }}</option></select></label>
        <label class="f party">{{ t('Paid to', '支払先') }}<input v-model="l.party" /></label>
        <button type="button" class="btn ghost sm rm" :aria-label="t('Remove', '削除') + ' ' + item(l.item_key, l.label)" @click="lines.splice(i, 1)">×</button>
        <div v-if="l.refundable" class="small muted back">{{ refundNote(l) }}</div>
      </div>
      <div v-if="!lines.length" class="muted small" style="margin: 8px 0">{{ t('No costs yet.', '費用はまだありません。') }}</div>

      <div class="row wrap act">
        <select v-model="adding" :aria-label="t('Add a cost', '費用を追加')" @change="addLine"><option value="">{{ t('Add a cost ...', '費用を追加 ...') }}</option><option v-for="i2 in items" :key="i2.key" :value="i2.key">{{ item(i2.key, i2.label) }}</option><option value="_other">{{ t('Something else', 'その他') }}</option></select>
      </div>
      <div class="grid2">
        <label class="f">{{ t('Port of loading', '積出港') }}<input v-model="port" list="jp-ports" /></label>
        <label class="f">{{ t('Logistics company', '物流業者') }}<select v-model="company"><option value="">{{ t('Cheapest', '最安') }}</option><option v-for="x in quote.companies" :key="x.party" :value="x.party">{{ x.party }} · {{ yen(x.totalJpy) }}</option></select></label>
      </div>
      <datalist id="jp-ports"><option v-for="p in ports" :key="p" :value="p" /></datalist>
      <div class="row wrap act">
        <button type="button" class="btn ghost sm" :disabled="busy" @click="fill">{{ t('Fill from the rates', '料金表から入力') }}</button>
        <button type="button" class="btn sm" :disabled="busy" @click="saveCosts">{{ t('Save costs', '費用を保存') }}</button>
        <span v-if="msgK" class="okmsg">{{ msgK }}</span>
      </div>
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
import { dealerBill, carMaxBidJpy, carResult, cifGuide, exportEstimate, pickRate, type Rate } from '@aim/core'

const props = defineProps<{ file: any }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { isStaff, isAdmin } = useAuth()
const { t, item, yen, today, why, rm } = useJp()
const { rate, loadRate } = useRate()

const lines = ref<any[]>([]), saved = ref<any[]>([]), items = ref<any[]>([]), rates = ref<Rate[]>([]), invoice = ref<any>(null)
const busy = ref(false), msgC = ref(''), msgK = ref(''), adding = ref(''), company = ref(''), port = ref(''), depPct = ref<number | null>(null)
const c = reactive<any>({ cif_charge_jpy: null, inland_charge_jpy: null, body_markup_jpy: null, giveback_jpy: null, body_on_top: false })
const err = ref('')
const bidFieldsLocked = computed(() => !!props.file.bid_id && !isStaff.value)
const bill = computed(() => dealerBill(props.file))
const maxBid = computed(() => carMaxBidJpy(props.file))

const num = (v: unknown) => (v == null || v === '' ? null : Number(v))
function resetCharges() {
  const f = props.file
  Object.assign(c, { cif_charge_jpy: num(f.cif_charge_jpy), inland_charge_jpy: num(f.inland_charge_jpy), body_markup_jpy: num(f.body_markup_jpy), giveback_jpy: Number(f.giveback_jpy) || null, body_on_top: !!f.body_on_top })
  port.value = f.export_port || ''
  if (depPct.value == null && f.deposit_jpy != null && Number(f.offer_jpy) > 0) depPct.value = Math.round((Number(f.deposit_jpy) / Number(f.offer_jpy)) * 1000) / 10
}

let uid = 0
const toLine = (r: any) => ({ uid: ++uid, id: r.id, item_key: r.item_key, label: r.label, amount: Number(r.amount_jpy), was: Number(r.amount_jpy), refundable: Number(r.refundable_jpy) || null, status: r.status, party: r.party || '', refund_status: r.refund_status || 'waiting', refund_expected: r.refund_expected, refund_received: r.refund_received })
const isRefundItem = (key: string | null) => items.value.find((i) => i.key === key)?.kind === 'refundable'
// a line that is all refund (consumption tax, recycle fee ...): "comes back" follows "paid" until it is typed differently
function follow(l: any, v: number | null) { if (isRefundItem(l.item_key) && (l.refundable == null || l.refundable === l.was)) l.refundable = v; l.was = v }
const refundNote = (l: any) => l.refund_status === 'returned' ? t('Returned', '還付済み') + (l.refund_received ? ' ' + l.refund_received : '') : l.refund_status === 'lost' ? t('Will not return: counted as a cost', '戻らないため費用に計上') : t('Waiting to come back', '還付待ち') + (l.refund_expected ? t(`, expected ${l.refund_expected}`, `(予定 ${l.refund_expected})`) : '')

const quote = computed(() => exportEstimate(rates.value, props.file.auction_house || null, port.value || null, today()))
const ports = computed(() => [...new Set(rates.value.map((r) => String(r.port || '').trim()).filter(Boolean))])

function newLine(key: string | null, label: string, amount: number | null = null, party = '') {
  return { uid: ++uid, id: null, item_key: key, label, amount, was: amount, refundable: key && isRefundItem(key) ? amount : null, status: 'estimate', party, refund_status: 'waiting' }
}
const LOGISTICS = ['land_transport', 'port_charges']
const chosen = () => company.value || quote.value.companies[0]?.party || null
function rateFor(key: string) {
  const party = LOGISTICS.includes(key) ? chosen() : null
  if (LOGISTICS.includes(key) && !party) return null
  return pickRate(rates.value, key, props.file.auction_house || null, today(), party, port.value || null)
}
function addLine() {
  const k = adding.value
  if (!k) return
  if (k === '_other') lines.value.push(newLine(null, ''))
  else {
    const i = items.value.find((x) => x.key === k), r = rateFor(k)
    lines.value.push(newLine(k, i?.label || k, r ? Number(r.amount_jpy) : null, r?.party || ''))
  }
  adding.value = ''
}
/** Adds the usual costs that have a rate and are not on the car yet. A relisting fee is only added by hand: it is charged only when a car is listed again. */
function fill() {
  const have = new Set(lines.value.map((l) => l.item_key).filter(Boolean))
  let added = 0
  for (const i of items.value) {
    if (have.has(i.key) || i.kind === 'refundable' || i.key === 'relisting') continue
    const r = rateFor(i.key)
    if (!r) continue
    lines.value.push(newLine(i.key, i.label, Number(r.amount_jpy), r.party || '')); added++
  }
  msgK.value = added ? t(`${added} cost(s) added. Press Save costs.`, `${added}件追加しました。「費用を保存」を押してください。`) : t('The rates have nothing new for this car.', 'この車両に追加できる料金はありません。')
}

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

async function saveCosts() {
  const bad = lines.value.find((l) => !l.item_key && !String(l.label || '').trim())
  if (bad) { err.value = t('Name every cost line', '費目名を入力してください'); return }
  busy.value = true; err.value = ''; msgK.value = ''
  try {
    const f = props.file
    const gone = saved.value.map((l) => l.id).filter((id) => !lines.value.some((l) => l.id === id))
    if (gone.length) { const d = await db.from('order_costs').delete().in('id', gone); if (d.error) throw d.error }
    for (const l of lines.value) {
      const row = { item_key: l.item_key, label: String(l.label || '').trim(), amount_jpy: Number(l.amount) || 0, refundable_jpy: Number(l.refundable) || 0, status: l.status, party: String(l.party || '').trim() || null, updated_at: new Date().toISOString() }
      const r = l.id ? await db.from('order_costs').update(row).eq('id', l.id) : await db.from('order_costs').insert({ ...row, file_id: f.id }).select('id').single()
      if (r.error) throw r.error
      if (!l.id && (r as any).data) l.id = (r as any).data.id
    }
    if ((port.value.trim() || null) !== (f.export_port || null)) { const p = await db.from('car_files').update({ export_port: port.value.trim() || null }).eq('id', f.id); if (p.error) throw p.error; emit('changed') }
    await Promise.all([loadCosts(), loadCommission()])
    msgK.value = t('Saved', '保存しました')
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
  lines.value = (r.data || []).map(toLine)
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
  const [i, r] = await Promise.all([db.from('cost_items').select('*').order('sort'), db.from('rate_card').select('*').limit(2000)])
  if (i.error || r.error) err.value = (i.error || r.error)!.message
  items.value = i.data || []; rates.value = ((r.data || []) as any[]).map((x) => ({ ...x, amount_jpy: Number(x.amount_jpy) }))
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
.cost { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)) auto; gap: 8px; align-items: end; padding: 10px 0; border-bottom: 1px solid var(--line); }
.cost .f { margin-top: 0; min-width: 0; } .cost .f input, .cost .f select { width: 100%; min-width: 0; }
.cost .name { grid-column: 1 / 4; }
.cost .rm { grid-column: 4; grid-row: 1; }
.cost .back { grid-column: 1 / -1; }
.up { color: var(--ok); } .down { color: var(--bad); }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } .cost { grid-template-columns: 1fr 1fr auto; } .cost .name { grid-column: 1 / 3; } .cost .rm { grid-column: 3; } .cost .party { grid-column: 1 / -1; } }
</style>
