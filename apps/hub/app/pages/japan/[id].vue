<template>
  <div>
    <JpNav />
    <BackLink to="/car-progress">{{ t('Car progress', '車両進捗') }}</BackLink>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!f" class="card muted">{{ t('This file was not found.', 'ファイルが見つかりません。') }}</div>
    <template v-else>
      <h1>{{ f.no }} · {{ [f.brand, f.model, f.grade, f.mfg_year].filter(Boolean).join(' ') }}</h1>
      <p class="sub">{{ partyOf(f) }}<template v-if="f.party_phone"> · {{ f.party_phone }}</template> · {{ source(f.source) }} <span class="chip" :class="where.cls">{{ where.label }}</span></p>

      <JpPipeline :key="'pipe' + f.id + f.round" :file="f" :stages="roundSteps" :inside="inside" :ticks="ticks" :money="moneyNow" :ship="shipNow" :problems="problems" :busy="busy" @mark="onMark" @tick="onTick" @result="onResult" @changed="stamp++; load(true)" />

      <ScrollRow class="tabrow"><div ref="tabsEl" class="tabs" role="tablist" :aria-label="t('Sections', 'セクション')">
        <div ref="pillEl" class="pill" />
        <button v-for="x in TABS" :key="x.key" type="button" role="tab" :class="{ on: tab === x.key }" :aria-selected="tab === x.key" @click="tab = x.key">{{ t(x.en, x.ja) }}</button>
      </div></ScrollRow>

      <div v-if="tab === 'over'" key="over" class="pane">
        <div class="cols">
          <div class="grid">
          <div class="card">
            <h2>{{ t('Deal', '取引条件') }}</h2>
            <div class="kv"><span>{{ t('Dealer’s highest offer', 'ディーラー上限額') }}</span><b>{{ yen(f.offer_jpy) }}</b></div>
            <div class="kv"><span>{{ t('The offer is', '上限額の条件') }}</span><b>{{ f.deal_basis === 'cif' ? t('Including CIF', 'CIF込み') : t('Excluding CIF', 'CIF別') }}</b></div>
            <div class="kv"><span>{{ t('Winning price to dealer', '落札価格の開示') }}</span><b>{{ f.sees_won_price ? t('Shown', '開示する') : t('Hidden', '非開示') }}</b></div>
            <div class="kv"><span>{{ t('Deposit asked', '手付金額') }}</span><b>{{ yen(f.deposit_jpy) }}</b></div>
            <div v-if="'purchase_type' in f && f.purchase_type" class="kv"><span>{{ t('Bought by', '仕入方法') }}</span><b>{{ buyType(f.purchase_type) }}</b></div>
            <div v-if="f.result === 'won'" class="kv"><span>{{ t('Purchase date', '購入日') }}</span><b>{{ f.won_at ? fmtMytDateTime(f.won_at) : '—' }}</b></div>
            <div v-if="f.result === 'won'" class="kv"><span>{{ t('Payment due date', '支払期限') }}</span><b>{{ f.auction_due || '—' }}</b></div>
            <div v-if="f.result === 'lost'" class="kv"><span>{{ t('Lost at the auction. It went up to', '落札できず。最終価格') }}</span><b>{{ f.lost_price_jpy != null ? yen(f.lost_price_jpy) : '—' }}</b></div>
            <template v-if="f.result === 'won'">
              <div class="kv"><span>{{ t('Winning price', '落札価格') }}</span><b>{{ yen(f.won_price_jpy) }}</b></div>
              <div v-if="price" class="kv total"><span>{{ t('Dealer pays for the car', '車両代の請求額') }}</span><b>{{ yen(price.priceJpy) }} <small class="muted">{{ price.cifIncluded ? t('CIF included', 'CIF込み') : t('plus CIF', '+CIF') }}</small></b></div>
              <div v-if="price?.overOffer" class="err">{{ t('Won above the dealer’s offer. They still pay their offer.', '落札価格が上限額を超えています。請求は上限額のままです。') }}</div>
            </template>

            <template v-if="f.bid_id">
              <p class="muted small" style="margin-top: 10px">{{ t('These come from the bid order.', 'この内容は入札データから反映されます。') }} <NuxtLink v-if="isStaff" to="/bids" class="ac">{{ t('Bid orders', '入札一覧') }}</NuxtLink></p>
            </template>
            <template v-else-if="!f.closed_at">
              <div v-if="f.result === 'bidding'" class="row wrap act">
                <span class="muted small">{{ t('Record the result (won or lost) in “Where this car is”, step 2.', '結果(落札・不成立)は「車両の進捗」のステップ2で入力します。') }}</span>
                <button class="btn ghost sm down" :disabled="busy" @click="cancelOrder">{{ t('Cancel order', '注文をキャンセル') }}</button>
              </div>
              <div v-else class="act"><button class="btn ghost sm" :disabled="busy" @click="backToBidding">{{ t('Back to bidding', '入札中に戻す') }}</button></div>
            </template>
          </div>

          <JpMoney :key="f.id" :file="f" @changed="stamp++; load(true)" />

          <div class="card">
            <h2>{{ t('Order steps', '進捗') }}</h2>
            <p class="muted small" style="margin: 4px 0 8px">{{ f.bid_id || f.ap_id ? t('The dealer sees each step and gets an alert.', '各ステップはディーラーに表示され、通知されます。') : t('The dealer is not told: this order was typed in by hand.', '手入力の注文のため、ディーラーには通知されません。') }}</p>
            <div v-for="u in steps" :key="u.id" class="step">
              <div style="min-width: 0"><b>{{ stage(u.stage) }}</b> <span class="muted small">{{ fmtMytDateTime(u.created_at).slice(0, 11) }}</span><div v-if="u.note" class="small muted">{{ u.note }}</div></div>
              <button class="btn ghost sm" :disabled="busy" @click="removeStep(u)">{{ t('Remove', '削除') }}</button>
            </div>
            <div v-if="!steps.length" class="muted small">{{ t('No steps yet.', 'まだありません。') }}</div>
            <div class="row wrap act">
              <select v-model="newStage" :aria-label="t('Add a step', 'ステップを追加')"><option value="">{{ t('Add a step ...', 'ステップを追加 ...') }}</option><option v-for="k in ORDER_STAGES" :key="k" :value="k">{{ stage(k) }}</option></select>
              <input v-model="newNote" :placeholder="f.bid_id || f.ap_id ? t('Note to the dealer (optional)', 'ディーラーへのメモ(任意)') : t('Note (optional)', 'メモ(任意)')" />
              <button class="btn sm" :disabled="busy || !newStage" @click="addStep">{{ t('Add', '追加') }}</button>
            </div>
          </div>
          </div>

        <div class="card">
          <h2>{{ t('Car and order', '車両・受注内容') }}</h2>
          <h3 class="sub">{{ t('Car', '車両') }}</h3>
          <div class="grid2">
            <label class="f">{{ t('Make', 'メーカー') }}<input v-model="e.brand" /></label>
            <label class="f">{{ t('Model', '車種') }}<input v-model="e.model" /></label>
            <label class="f">{{ t('Grade', '評価点') }}<input v-model="e.grade" /></label>
            <label v-if="'model_code' in f" class="f">{{ t('Model code', '型式') }}<input v-model="e.model_code" /></label>
            <label class="f">{{ t('Year', '年式') }}<input v-model="e.mfg_year" inputmode="numeric" /></label>
            <label v-if="'first_reg_month' in f" class="f">{{ t('First registration month', '初度登録月') }}<select v-model="e.first_reg_month"><option :value="null">—</option><option v-for="m in 12" :key="m" :value="m">{{ String(m).padStart(2, '0') }}</option></select></label>
            <label class="f">{{ t('Chassis number', '車台番号') }}<input v-model="e.chassis_no" /></label>
            <label v-if="'engine_no' in f" class="f">{{ t('Engine number', 'エンジン番号') }}<input v-model="e.engine_no" /></label>
            <label v-if="'engine_cc' in f" class="f">{{ t('Engine size (cc)', '排気量 (cc)') }}<NumInput v-model="e.engine_cc" /></label>
            <label v-if="'fuel' in f" class="f">{{ t('Fuel', '燃料') }}<input v-model="e.fuel" /></label>
            <label class="f">{{ t('Colour', '色') }}<input v-model="e.color" /></label>
            <label v-if="'color_code' in f" class="f">{{ t('Colour code', 'カラーコード') }}<input v-model="e.color_code" /></label>
            <label class="f">{{ t('Mileage (km)', '走行距離 (km)') }}<NumInput v-model="e.mileage_km" /></label>
            <label v-if="'seats' in f" class="f">{{ t('Seats', '乗車定員') }}<NumInput v-model="e.seats" /></label>
            <label v-if="'plate_shaken' in f" class="f">{{ t('Alive shaken / number plate', '有効な車検・ナンバー') }}
              <select v-model="e.plate_shaken"><option :value="null">{{ t('Not known yet', '未確認') }}</option><option value="have">{{ t('Have', 'あり') }}</option><option value="none">{{ t('Don’t have', 'なし') }}</option></select>
              <span class="muted small">{{ t('Decides whether the port step needs the deregistration.', 'ポート工程で抹消登録が必要かどうかが決まります。') }}</span></label>
          </div>
          <h3 class="sub">{{ t('Auction', 'オークション') }}</h3>
          <div class="grid2">
            <label class="f">{{ t('Auction house or seller', 'オークション会場・仕入先') }}<input v-model="e.auction_house" /></label>
            <label class="f">{{ t('Lot number', '出品番号') }}<input v-model="e.lot_no" /></label>
            <label class="f">{{ t('Auction date', '開催日') }}<input v-model="e.auction_date" type="date" /></label>
            <label v-if="'purchase_type' in f" class="f">{{ t('Bought by', '仕入方法') }}<select v-model="e.purchase_type"><option :value="null">—</option><option v-for="k in ['bid', 'buy']" :key="k" :value="k">{{ buyType(k) }}</option></select></label>
            <label v-if="f.result === 'won'" class="f">{{ t('Purchase date and time', '購入日時') }}<input v-model="e.won_local" type="datetime-local" /><span class="muted small">{{ t('Malaysia time. Used for the commission month.', 'マレーシア時間。コミッションの対象月に使われます。') }}</span></label>
            <label class="f">{{ t('Payment due date', '支払期限') }}<input v-model="e.auction_due" type="date" /><span class="muted small">{{ t('The deadline to pay the auction house (USS, TAA, ASNET ...).', '会場(USS・TAA・ASNETなど)への支払期限。') }}</span></label>
          </div>
          <h3 class="sub">{{ t('Order and amount', '受注・金額') }}</h3>
          <div class="grid2">
            <template v-if="!f.bid_id">
              <label class="f">{{ t('Order came from', '受注経路') }}<select v-model="e.source"><option v-for="k in ['whatsapp', 'phone', 'stock']" :key="k" :value="k">{{ source(k) }}</option></select></label>
              <template v-if="'dealer_id' in f">
                <label v-if="e.source !== 'stock'" class="f" style="grid-column: 1 / -1">{{ t('Dealer', 'ディーラー') }}<select v-model="e.dealer_id"><option :value="null">{{ t('Choose the dealer', 'ディーラーを選択') }}</option><option v-for="d in dealerOptions" :key="d.id" :value="d.id">{{ d.name }}<template v-if="!d.ap_id"> ({{ t('no account', 'アカウントなし') }})</template></option></select>
                  <span v-if="!e.dealer_id && e.party_name" class="small" style="color: var(--warn)">{{ t('Typed before: ', '以前の入力: ') }}{{ e.party_name }}. {{ t('Pick the dealer from the list.', '一覧からディーラーを選んでください。') }}</span>
                  <span class="muted small">{{ t('Only AP holders with an active account are listed. Not in the list? ', 'アクティブなAPホルダーのみ表示されます。一覧にない場合: ') }}<NuxtLink v-if="isStaff" to="/aps?tab=dealers" class="ac">{{ t('Add the dealer first', '先にディーラーを登録') }}</NuxtLink><template v-else>{{ t('ask the sales staff to add the dealer', '営業担当にディーラー登録を依頼してください') }}</template></span></label>
              </template>
              <template v-else>
                <label class="f">{{ t('Dealer name', 'ディーラー名') }}<input v-model="e.party_name" /></label>
                <label class="f">{{ t('Phone', '電話番号') }}<input v-model="e.party_phone" inputmode="tel" /></label>
              </template>
              <label class="f">{{ t('Dealer’s highest offer (¥)', 'ディーラー上限額 (¥)') }}<NumInput v-model="e.offer_jpy" /></label>
              <label class="f">{{ t('The offer is', '上限額の条件') }}<select v-model="e.deal_basis"><option value="bid_plus_fixed">{{ t('Excluding CIF', 'CIF別') }}</option><option value="cif">{{ t('Including CIF', 'CIF込み') }}</option></select></label>
              <label v-if="e.deal_basis === 'bid_plus_fixed' && 'cif_charge_jpy' in f" class="f">{{ t('Our CIF (¥)', '当社CIF (¥)') }}<NumInput v-model="e.cif_charge_jpy" /><span class="muted small">{{ t('The offer excludes CIF, so CIF is added on top. Leave empty to use the CIF table; type an amount to overwrite it.', '上限額はCIF別のため、CIFが加算されます。空欄ならCIF料金表を使い、金額を入力すると上書きします。') }}</span></label>
            </template>
            <label class="f">{{ t('Salesperson', '営業担当') }}<select v-model="e.salesperson_id"><option :value="null">—</option><option v-for="s in staff" :key="s.id" :value="s.id">{{ s.name }}</option></select></label>
          </div>
          <label v-if="!f.bid_id" class="row small" style="justify-content: flex-start; gap: 8px; margin-top: 12px"><input v-model="e.sees_won_price" type="checkbox" style="width: auto; height: auto" /> {{ t('The dealer sees the final winning price and pays it', 'ディーラーに落札価格を開示し、その金額で請求する') }}</label>
          <label class="f">{{ t('Note (staff only)', 'メモ(社内のみ)') }}<textarea v-model="e.note" rows="3" /></label>
          <div v-if="msg" class="okmsg" style="margin-top: 8px">{{ msg }}</div>
          <div class="row wrap act">
            <button class="btn" :disabled="busy" @click="save">{{ t('Save', '保存') }}</button>
            <button v-if="!f.closed_at" class="btn ghost" :disabled="busy" @click="close">{{ t('Close the case', '案件を完了する') }}</button>
            <button v-else class="btn ghost" :disabled="busy" @click="reopen">{{ t('Reopen', '再開する') }}</button>
          </div>
        </div>
        </div>
      </div>

      <div v-else-if="tab === 'costs'" key="costs" class="pane"><JpCosts :key="'costs' + f.id + stamp" :file="f" @changed="stamp++" /></div>

      <div v-else-if="tab === 'money'" key="money" class="pane grid">
          <JpPayments :key="'pay' + f.id" :file="f" :stamp="stamp" @changed="stamp++; load(true)" />

          <JpDealer v-if="!f.bid_id && isStaff" :key="'dealer' + f.id" :file="f" :people="dealers" @changed="stamp++; load(true)" />

      </div>

      <div v-else key="ship" class="pane grid">
          <JpShipment :key="'ship' + f.id" :file="f" :stamp="stamp" @changed="stamp++; load(true)" />

          <JpDocs :key="'docs' + f.id" :file="f" :stamp="stamp" />

      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { ORDER_STAGES, STEP_MARK, pipelineOf, dealerCarPrice, fmtMytDateTime, type PipelineStep } from '@aim/core'

const db = useDb()
const route = useRoute()
const { t, stage, source, standing, yen, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const { isStaff, isAdmin, user } = useAuth()
const billOptions = ref<{ id: string; name: string }[]>([]), billIssued = ref(false), billOrder = ref<string | null>(null)
const billLocked = computed(() => billIssued.value && !isAdmin.value)
const f = ref<any>(null), steps = ref<any[]>([]), staff = ref<any[]>([]), dealers = ref<any[]>([])
// only dealers with an AP holder account can be picked; the dealer already on this file stays in the list so it does not go blank
const dealerOptions = computed(() => dealers.value.filter((d) => d.ap_id || d.id === f.value?.dealer_id))
const stamp = ref(0)      // goes up when something changes that the money and shipment cards read
const loading = ref(true), busy = ref(false), err = ref(''), msg = ref('')
const e = reactive<any>({}), wonPrice = ref<number | null>(null), newStage = ref(''), newNote = ref('')
// ── steps and tasks, round by round ──
const progress = ref<any[]>([]), tickRows = ref<any[]>([]), problems = ref<any[]>([]), moneyNow = ref<any>(null), shipNow = ref<any>(null)
const round = computed(() => Number(f.value?.round) || 1)
const roundSteps = computed(() => steps.value.filter((s) => (s.round ?? 1) === round.value))
const inside = computed(() => progress.value.filter((p) => p.round === round.value))
const ticks = computed(() => new Set(tickRows.value.filter((x) => x.round === round.value).map((x) => x.task as string)))
const line = computed(() => pipelineOf(f.value, roundSteps.value.map((s) => s.stage), inside.value.map((p) => p.step)))
// ── the tabs ──
const TABS = [{ key: 'over', en: 'Overview', ja: '概要' }, { key: 'costs', en: 'Costs', ja: '費用' }, { key: 'money', en: 'Payments', ja: '入金・支払' }, { key: 'ship', en: 'Shipping & documents', ja: '船積み・書類' }]
const tab = ref('over')
const tabsEl = ref<HTMLElement>(), pillEl = ref<HTMLElement>()
useSlidePill(tabsEl, pillEl, 'button.on', false, () => tab.value + (f.value?.id || '') + (t('a', 'b')))
const where = computed(() => standing(f.value, line.value.now))
const price = computed(() => dealerCarPrice(f.value))

const EDIT = ['brand', 'model', 'mfg_year', 'chassis_no', 'engine_no', 'bill_company', 'auction_house', 'lot_no', 'auction_date', 'auction_due', 'purchase_type', 'grade', 'color', 'mileage_km', 'salesperson_id', 'note', 'first_reg_month', 'model_code', 'engine_cc', 'fuel', 'color_code', 'seats', 'plate_shaken']
const buyType = (k: string) => (k === 'buy' ? t('One price buy', 'ワンプライス購入') : t('Bid won', '入札落札'))
// the purchase date is kept as a moment; the form shows and takes Malaysia time (UTC+8)
const toLocal = (iso: string | null) => (iso ? new Date(new Date(iso).getTime() + 8 * 3600_000).toISOString().slice(0, 16) : '')
const fromLocal = (s: string) => (s ? new Date(s + ':00+08:00').toISOString() : null)
const EDIT_HAND = ['source', 'dealer_id', 'party_name', 'party_phone', 'offer_jpy', 'deal_basis', 'sees_won_price', 'cif_charge_jpy']      // on a file made from a bid these belong to the bid
const NUMBERS = ['mileage_km', 'offer_jpy', 'cif_charge_jpy', 'engine_cc', 'seats', 'first_reg_month']

async function load(keepForm = false) {
  const id = String(route.params.id)
  const r = await db.from('car_files').select('*').eq('id', id).maybeSingle()
  if (r.error) { err.value = r.error.message; loading.value = false; return }
  f.value = r.data
  if (f.value) {
    const [u, p, dl] = await Promise.all([
      db.from('order_updates').select('*').eq('file_id', id).order('created_at'),
      db.rpc('japan_people'),
      db.rpc('jp_dealers'),
    ])
    if (u.error || p.error) err.value = (u.error || p.error)!.message
    const bo = f.value.dealer_id ? await db.from('dealer_companies').select('id,name').eq('dealer_id', f.value.dealer_id).eq('active', true).order('name') : null
    billOptions.value = (bo?.data as any[]) || []
    const ci = (await db.rpc('car_file_invoice', { p_file: id })).data as any
    billIssued.value = !!ci?.issued; billOrder.value = ci?.id || null
    steps.value = u.data || []; staff.value = (p.data as any)?.staff || []; dealers.value = (dl.data as any[]) || []
    if (!keepForm) { for (const k of [...EDIT, ...EDIT_HAND]) if (k in f.value) e[k] = NUMBERS.includes(k) && f.value[k] != null ? Number(f.value[k]) : f.value[k]; e.won_local = toLocal(f.value.won_at) }
  }
  loading.value = false
}

/** One change to the file, then read it again. keepForm: do not throw away what is being typed in the details. */
async function patch(row: Record<string, unknown>, keepForm = true) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.from('car_files').update(row).eq('id', f.value.id)
  if (error) err.value = error.message
  else await load(keepForm)
  busy.value = false
  return !error
}
// a different dealer has different companies: the pick is cleared and the new list loaded
watch(() => e.dealer_id, async (id) => {
  if (!f.value || id === undefined) return
  const r = id ? await db.from('dealer_companies').select('id,name').eq('dealer_id', id).eq('active', true).order('name') : null
  billOptions.value = (r?.data as any[]) || []
  if (e.bill_company && !billOptions.value.some((c) => c.id === e.bill_company)) e.bill_company = null
})
async function save() {
  const year = String(e.mfg_year ?? '').trim()
  msg.value = ''
  if (!String(e.brand || '').trim() || !String(e.model || '').trim()) { err.value = t('Type the make and model', 'メーカーと車種を入力してください'); return }
  if (year && !(/^\d{4}$/.test(year) && +year >= 1950 && +year <= 2100)) { err.value = t('The year should be 4 digits', '年式は4桁で入力してください'); return }
  if (!f.value.bid_id && 'dealer_id' in f.value) {
    if (e.source === 'stock') { e.dealer_id = null; e.party_name = 'PAW-J stock' }
    else if (!e.dealer_id) { err.value = t('Choose the dealer from the list', '一覧からディーラーを選択してください'); return }
    else if (!e.offer_jpy) { err.value = t('The dealer’s offer is needed', 'ディーラー上限額が必要です'); return }
    else if (e.dealer_id !== f.value.dealer_id) e.party_name = dealers.value.find((d) => d.id === e.dealer_id)?.name || e.party_name
  } else if (!f.value.bid_id && (!String(e.party_name || '').trim() || (!e.offer_jpy && e.source !== 'stock'))) { err.value = e.source === 'stock' ? t('Type a name for the buyer, or leave PAW-J stock', 'ディーラー名を入力してください') : t('The dealer name and offer are needed', 'ディーラー名と上限額が必要です'); return }
  const row: Record<string, unknown> = {}
  for (const k of (f.value.bid_id ? EDIT : [...EDIT, ...EDIT_HAND]).filter((x) => x in f.value)) row[k] = typeof e[k] === 'string' ? e[k].trim() || null : e[k]
  // an issued invoice: the company is changed through the invoice (frozen copy refreshed, logged, dealer told)
  if (billIssued.value && billOrder.value && (e.bill_company || null) !== (f.value.bill_company || null)) {
    const r = await db.rpc('money_inv_company_set', { p_order: billOrder.value, p_company: e.bill_company || null })
    if (r.error) { err.value = r.error.message; return }
  }
  if (billIssued.value) delete row.bill_company
  row.mfg_year = year ? +year : null
  if (f.value.result === 'won' && 'won_at' in f.value && e.won_local) row.won_at = fromLocal(e.won_local)
  if (await patch(row, false)) msg.value = t('Saved', '保存しました')
}
function onResult(e: { result: 'won' | 'lost'; price: number }) { return e.result === 'won' ? markWon(e.price) : patch({ result: 'lost', lost_price_jpy: e.price, won_price_jpy: null }) }
async function markWon(wp: number) {
  const over = !f.value.sees_won_price && Number(wp) > Number(f.value.offer_jpy)
  if (over && !await askYes(t('The winning price is above the dealer’s offer. They will still pay their offer, so check the price.', '落札価格が上限額を超えています。請求は上限額のままです。価格を確認してください。'),
    { title: t('Price above the offer', '上限額を超えています'), ok: t('Save the win', '落札を保存'), cancel: t('Go back', '戻る'), danger: true })) return
  await patch({ result: 'won', won_price_jpy: wp, lost_price_jpy: null })
}
const setResult = (result: string) => patch({ result, won_price_jpy: null, lost_price_jpy: null })
async function cancelOrder() {
  if (await askYes(t('Cancel this order? The file is kept.', 'この注文をキャンセルしますか?ファイルは残ります。'), { title: t('Cancel order', '注文をキャンセル'), ok: t('Cancel the order', 'キャンセルする'), cancel: t('Keep it', 'そのままにする'), danger: true })) await setResult('cancelled')
}
async function backToBidding() {
  if (f.value.result === 'won' && !await askYes(t('Take this car back to bidding? The winning price is cleared.', '入札中に戻しますか?落札価格は消去されます。'), { title: t('Back to bidding', '入札中に戻す'), ok: t('Take it back', '戻す'), cancel: t('Keep it', 'そのままにする') })) return
  await setResult('bidding')
}
async function close() {
  if (await askYes(t('Close this case? You can reopen it later.', 'この案件を完了しますか?後で再開できます。'), { title: t('Close the case', '案件を完了する'), ok: t('Close it', '完了する'), cancel: t('Not yet', 'まだ') })) await patch({ closed_at: new Date().toISOString() })
}
const reopen = () => patch({ closed_at: null })
async function addStep() {
  busy.value = true; err.value = ''
  const { error } = await db.from('order_updates').insert({ file_id: f.value.id, stage: newStage.value, note: newNote.value.trim() || null })
  if (error) err.value = error.message
  else { newStage.value = ''; newNote.value = ''; await load(true) }
  busy.value = false
}
async function loadPipe() {
  const id = String(route.params.id)
  const [p, k, pr, m, sh] = await Promise.all([
    db.from('car_progress').select('*').eq('file_id', id), db.from('car_task_ticks').select('*').eq('file_id', id),
    db.from('car_problems').select('*').eq('file_id', id).order('created_at'), db.rpc('jp_file_money', { p_file: id }), db.from('car_shipments').select('eta').eq('file_id', id).maybeSingle(),
  ])
  // before database file 100 there is nothing here: the pipeline then only shows the dealer's steps
  progress.value = p.error ? [] : p.data || []; tickRows.value = k.error ? [] : k.data || []; problems.value = pr.error ? [] : pr.data || []
  moneyNow.value = m.error ? null : m.data; shipNow.value = sh.error ? null : sh.data
}
async function onMark(step: PipelineStep, on: boolean) {
  const mk = STEP_MARK[step], id = f.value.id
  if (mk.kind === 'auto') return
  busy.value = true; err.value = ''
  let r: any
  if (mk.kind === 'stage') {
    if (on) r = await db.from('order_updates').insert({ file_id: id, stage: mk.stage })
    else { const last = roundSteps.value.filter((s) => s.stage === mk.stage).at(-1); r = last ? await db.from('order_updates').delete().eq('id', last.id) : {} }
  } else if (on) r = await db.from('car_progress').upsert({ file_id: id, round: round.value, step, done_by: user.value?.id }, { onConflict: 'file_id,round,step' })
  else r = await db.from('car_progress').delete().eq('file_id', id).eq('round', round.value).eq('step', step)
  if (r.error) err.value = r.error.message
  else { stamp.value++; await load(true) }
  busy.value = false
}
async function onTick(task: string, on: boolean) {
  const id = f.value.id
  const r = on ? await db.from('car_task_ticks').upsert({ file_id: id, round: round.value, task, done_by: user.value?.id }, { onConflict: 'file_id,round,task' }) : await db.from('car_task_ticks').delete().eq('file_id', id).eq('round', round.value).eq('task', task)
  if (r.error) { err.value = r.error.message; return }
  await loadPipe()
}
watch(stamp, loadPipe)
async function removeStep(u: any) {
  if (!await askYes(t('Remove this step?', 'このステップを削除しますか?'), { title: stage(u.stage), ok: t('Remove', '削除'), cancel: t('Keep it', 'そのままにする'), danger: true })) return
  busy.value = true; err.value = ''
  const { error } = await db.from('order_updates').delete().eq('id', u.id)
  if (error) err.value = error.message
  else await load(true)
  busy.value = false
}

onMounted(async () => { await load(); await loadPipe() })
</script>

<style scoped>
.tabrow { margin: 14px 0; }
.tabs { position: relative; display: flex; gap: 4px; background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 5px; min-width: max-content; }
.tabs .pill { top: 5px; bottom: 5px; height: auto; right: auto; border-radius: 9px; }
.tabs button { position: relative; z-index: 1; flex: 1 0 auto; background: none; border: 0; color: var(--mu); font: inherit; padding: 9px 18px; border-radius: 9px; cursor: pointer; transition: color .25s; white-space: nowrap; }
.tabs button:hover { color: var(--tx); } .tabs button.on { color: var(--onac, #1a0b05); font-weight: 700; }
.pane { display: grid; gap: 14px; grid-template-columns: minmax(0, 1fr); animation: rise .35s ease; }
@keyframes rise { from { opacity: 0; transform: translateY(8px); } to { opacity: 1; transform: none; } }
@media (prefers-reduced-motion: reduce) { .pane { animation: none; } }
.cols { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; margin-top: 14px; align-items: start; }
.kv { display: flex; justify-content: space-between; gap: 12px; padding: 7px 0; border-bottom: 1px solid var(--line); }
.kv b { text-align: right; }
.kv.total { border-top: 2px solid var(--tx); }
.act { gap: 8px; margin-top: 12px; justify-content: flex-start; align-items: flex-end; }
.act > input { flex: 1; min-width: 150px; }
.step { display: flex; justify-content: space-between; gap: 10px; align-items: flex-start; padding: 8px 0; border-bottom: 1px solid var(--line); }
h3.sub { margin: 20px 0 0; padding-top: 14px; border-top: 1px solid var(--line); font-size: 12px; color: var(--mu); text-transform: uppercase; letter-spacing: .04em; font-weight: 600; }
h2 + h3.sub { margin-top: 8px; padding-top: 0; border-top: 0; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-top: 12px; }
.grid2 .f { margin-top: 0; }
.down { color: var(--bad); }
@media (max-width: 900px) { .cols { grid-template-columns: minmax(0, 1fr); } }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } }
</style>
