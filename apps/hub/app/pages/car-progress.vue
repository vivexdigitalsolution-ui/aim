<template>
  <div>
    <JpNav />
    <h1>{{ t('Car progress', '車両進捗') }}</h1>
    <p class="sub">{{ t('One file for each car, from our system or typed in by hand. A won bid gets its file by itself.', '車両1台につき1ファイル。システムの入札でも手入力でも管理できます。落札した入札は自動でファイルになります。') }}</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px; justify-content: flex-start">
      <span v-for="x in tabs" :key="x.key" class="chip tag" :class="{ on: tab === x.key }" @click="tab = x.key">{{ x.label }} <small>{{ countOf(x.key) }}</small></span>
      <span class="grow" />
      <input v-model="q" :placeholder="t('Search car, dealer, number', '車両・ディーラー・番号で検索')" style="max-width: 260px" />
      <select v-model="sort" :aria-label="t('Sort by', '並び替え')" style="max-width: 200px">
        <option v-for="o in sorts" :key="o.key" :value="o.key">{{ o.label }}</option>
      </select>
      <button class="btn" @click="openNew">{{ t('New order', '新規受注') }}</button>
    </div>

    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
    <div v-else class="grid">
      <NuxtLink v-for="f in shown" :key="f.id" :to="`/japan/${f.id}`" class="card file">
        <div style="min-width: 0">
          <b>{{ [f.brand, f.model, f.mfg_year].filter(Boolean).join(' ') }}</b>
          <div class="muted small">{{ [f.no, f.source === 'stock' ? null : source(f.source), f.auction_house, f.lot_no ? t('lot ', '出品番号 ') + f.lot_no : null, f.chassis_no].filter(Boolean).join(' · ') }}</div>
          <div v-if="f.result === 'won'" class="small dates">
            <span><i>{{ t('Purchase date', '購入日') }}</i><b>{{ f.won_at ? day(f.won_at) : '—' }}</b></span>
            <span><i>{{ t('Success', '成約') }}</i><b>{{ f.purchase_type ? buyType(f.purchase_type) : '—' }}</b></span>
            <span :class="{ late: dueLate(f) }"><i>{{ t('Payment due', '支払期限') }}</i><b>{{ f.auction_due || '—' }}</b></span>
          </div>
          <div class="small">{{ partyOf(f) }}<span v-if="nameOf(f.salesperson_id)" class="muted"> · {{ t('Sales', '営業') }}: {{ nameOf(f.salesperson_id) }}</span></div>
        </div>
        <div class="side2">
          <span class="chip" :class="where(f).cls">{{ where(f).label }}</span>
          <div class="small muted">{{ f.result === 'won' ? t('Won ', '落札 ') + yen(f.won_price_jpy) : t('Offer ', '上限 ') + yen(f.offer_jpy) }}</div>
        </div>
      </NuxtLink>
    </div>

    <div v-if="form" class="overlay" @click.self="form = null">
      <div class="dialog" role="dialog" :aria-label="t('New order', '新規受注')">
        <div class="row"><h2>{{ t('New order', '新規受注') }}</h2><button class="btn ghost sm" @click="form = null">{{ t('Close', '閉じる') }}</button></div>
        <p class="muted small">{{ t('For an order taken by phone, WhatsApp or another way. For a bid placed in the app, open its file from Bid orders.', '電話・WhatsAppなどで受けた注文用です。アプリからの入札は「Bid orders」からファイルを開いてください。') }}</p>

        <div class="row wrap" style="gap: 6px; justify-content: flex-start">
          <span class="chip tag" :class="{ on: !byHand }" @click="byHand = false">{{ t('Pick from car list', '車両リストから選ぶ') }}</span>
          <span class="chip tag" :class="{ on: byHand }" @click="typeByHand">{{ t('Type by hand', '手入力') }}</span>
        </div>
        <template v-if="!byHand">
          <label class="f">{{ t('Search make, model or lot number', 'メーカー・車種・出品番号で検索') }}<input v-model="lotQ" @input="searchLots" /></label>
          <div v-if="found.length" class="found">
            <button v-for="l in found" :key="l.id" type="button" @click="useLot(l)"><b>{{ l.brand }} {{ l.model }}</b> <span class="muted small">{{ [l.mfg_year, l.venue, t('lot ', '出品番号 ') + l.lot_no, l.auction_date].filter(Boolean).join(' · ') }}</span></button>
          </div>
          <div v-else-if="lotQ.trim().length > 1 && searched" class="muted small">{{ t('Not in the car list. Use "Type by hand".', '車両リストにありません。「手入力」を使ってください。') }}</div>
          <div v-if="form.lot_id" class="okmsg">{{ t('Picked from the car list. Check the details below.', '車両リストから選びました。内容を確認してください。') }}</div>
        </template>

        <div class="grid2">
          <label class="f">{{ t('Make', 'メーカー') }}<input v-model="form.brand" /></label>
          <label class="f">{{ t('Model', '車種') }}<input v-model="form.model" /></label>
          <label class="f">{{ t('Year', '年式') }}<input v-model="form.mfg_year" inputmode="numeric" /></label>
          <label class="f">{{ t('Chassis number', '車台番号') }}<input v-model="form.chassis_no" /></label>
          <label class="f">{{ t('Engine number', 'エンジン番号') }}<input v-model="form.engine_no" /></label>
          <label class="f">{{ t('Auction house or seller', 'オークション会場・仕入先') }}<input v-model="form.auction_house" /></label>
          <label class="f">{{ t('Lot number', '出品番号') }}<input v-model="form.lot_no" /></label>
          <label class="f">{{ t('Auction date', '開催日') }}<input v-model="form.auction_date" type="date" /></label>
          <label class="f">{{ t('Grade', '評価点') }}<input v-model="form.grade" /></label>
          <label class="f">{{ t('Colour', '色') }}<input v-model="form.color" /></label>
          <label class="f">{{ t('Mileage (km)', '走行距離 (km)') }}<NumInput v-model="form.mileage_km" /></label>
        </div>

        <div class="grid2">
          <label class="f">{{ t('Order came from', '受注経路') }}<select v-model="form.source"><option v-for="k in ['whatsapp', 'phone', 'stock']" :key="k" :value="k">{{ source(k) }}</option></select></label>
          <label class="f">{{ t('Salesperson', '営業担当') }}<select v-model="form.salesperson_id"><option :value="null">—</option><option v-for="s in staff" :key="s.id" :value="s.id">{{ s.name }}</option></select></label>
          <label v-if="form.source === 'stock'" class="f">{{ t('Bought by', '仕入方法') }}<select v-model="form.bought"><option value="">—</option><option value="bid">{{ t('Bid won', '入札落札') }}</option><option value="buy">{{ t('One price buy', 'ワンプライス購入') }}</option></select></label>
          <label v-if="form.source !== 'stock'" class="f" style="grid-column: 1 / -1">{{ t('Dealer', 'ディーラー') }}<select v-model="form.dealer_id" @change="pickDealer"><option :value="null">{{ t('Choose the dealer', 'ディーラーを選択') }}</option><option v-for="d in dealers.filter((x) => x.ap_id)" :key="d.id" :value="d.id">{{ d.name }}</option></select>
            <span class="muted small">{{ t('Only AP holders with an active account are listed. Not in the list? ', 'アクティブなAPホルダーのみ表示されます。一覧にない場合: ') }}<NuxtLink v-if="isStaff" to="/aps?tab=dealers" class="ac">{{ t('Add the dealer first', '先にディーラーを登録') }}</NuxtLink><template v-else>{{ t('ask the sales staff to add the dealer', '営業担当にディーラー登録を依頼してください') }}</template></span></label>
          <label v-if="form.source !== 'stock'" class="f">{{ t('Dealer’s highest offer (¥)', 'ディーラー上限額 (¥)') }}<NumInput v-model="form.offer_jpy" /></label>
          <label v-if="form.source !== 'stock'" class="f">{{ t('The offer is', '上限額の条件') }}<select v-model="form.deal_basis"><option value="bid_plus_fixed">{{ t('Excluding CIF', 'CIF別') }}</option><option value="cif">{{ t('Including CIF', 'CIF込み') }}</option></select></label>
          <label v-if="form.source !== 'stock'" class="f">{{ t('Deposit type', '手付金の方式') }}<select v-model="form.dep_mode"><option value="percent">{{ t('Percent of the offer', '上限額に対する割合 (%)') }}</option><option value="fixed">{{ t('Fixed ¥', '定額 ¥') }}</option></select></label>
          <label v-if="form.source !== 'stock'" class="f">{{ form.dep_mode === 'percent' ? t('Deposit (%)', '手付金 (%)') : t('Deposit (¥)', '手付金 (¥)') }}<NumInput :key="form.dep_mode" v-model="form.dep_value" :decimal="form.dep_mode === 'percent'" /></label>
        </div>
        <div v-if="form.source !== 'stock'" class="small muted">{{ t('Deposit asked', '手付金額') }}: <b>{{ yen(deposit) }}</b></div>

        <div v-if="form.source !== 'stock'" class="cif" :aria-label="t('CIF for this order', 'この注文のCIF')">
          <div class="small muted">{{ t('CIF guideline (staff only)', 'CIF目安(社内のみ)') }}: <b>{{ guide ? yen(guide.jpy) + (guide.pct != null ? ` (${guide.pct}%)` : '') : t('type the offer first', '上限額を入力してください') }}</b></div>
          <label class="f">{{ t('CIF for this customer (¥)', 'このお客様のCIF (¥)') }}<NumInput v-model="form.cif_jpy" /></label>
          <div class="row wrap" style="gap: 8px; justify-content: flex-start">
            <button v-if="guide && form.cif_jpy !== guide.jpy" type="button" class="btn ghost sm" @click="form.cif_jpy = guide.jpy">{{ t('Use the guideline', '目安を使う') }}</button>
            <span v-if="above != null" class="chip" :class="above < 0 ? 'warn' : 'ok'">{{ above === 0 ? t('same as the guideline', '目安と同じ') : (above > 0 ? '+' : '') + yen(above) + (above > 0 ? t(' above the guideline', ' 目安より高い') : t(' under the guideline', ' 目安より低い')) }}</span>
          </div>
          <div v-if="dealer && dealer.cif_jpy != null" class="small muted">{{ t('Confirmed for this dealer: ', 'このディーラーの確定額: ') }}{{ yen(dealer.cif_jpy) }}</div>
          <div v-else-if="form.cif_jpy == null" class="small" style="color: var(--warn)">{{ t('No CIF confirmed yet. An order cannot be saved without it.', 'CIFが未確定です。確定しないと受注を保存できません。') }}</div>
          <label v-if="isStaff && dealer?.ap_id && form.cif_jpy != null && form.cif_jpy !== numOrNull(dealer.cif_jpy)" class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="form.keep_cif" type="checkbox" style="width: auto; height: auto" /> {{ t('Also keep it as this dealer’s CIF', 'このディーラーのCIFとして保存する') }}</label>
        </div>
        <label v-if="form.source !== 'stock'" class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="form.sees_won_price" type="checkbox" style="width: auto; height: auto" /> {{ t('The dealer sees the final winning price and pays it', 'ディーラーに落札価格を開示し、その金額で請求する') }}</label>
        <label class="f">{{ t('Note (staff only)', 'メモ(社内のみ)') }}<textarea v-model="form.note" rows="2" /></label>
        <p v-if="form.source === 'stock'" class="muted small">{{ t('PAW-J’s own stock: no dealer yet. When a buyer is found, open the car file and enter the dealer and their price.', 'PAW-Jの在庫車:買い手が決まるまでディーラーは不要です。買い手が決まったら車両ファイルでディーラーと価格を入力してください。') }}</p>
        <div v-if="formErr" class="err">{{ formErr }}</div>
        <div><button class="btn" :disabled="busy" @click="save">{{ t('Save order', '受注を保存') }}</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { pipelineOf, depositJpy, cifGuide } from '@aim/core'

const db = useDb()
const { user, isStaff } = useAuth()
const { t, source, standing, yen, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const guideRows = ref<any[]>([])
const files = ref<any[]>([]), steps = ref<any[]>([]), staff = ref<any[]>([]), dealers = ref<any[]>([])
const dealerErr = ref('')
const loading = ref(true), err = ref(''), tab = ref('open'), q = ref('')
const nameOf = (id: string | null) => staff.value.find((s) => s.id === id)?.name || ''

const progress = ref<any[]>([])
const stagesOf = (f: any) => steps.value.filter((s) => s.file_id === f.id && (s.round ?? 1) === (f.round ?? 1)).map((s) => s.stage)
const insideOf = (f: any) => progress.value.filter((p) => p.file_id === f.id && p.round === (f.round ?? 1)).map((p) => p.step)
const where = (f: any) => standing(f, pipelineOf(f, stagesOf(f), insideOf(f)).now)
const isOpen = (f: any) => !f.closed_at && (f.result === 'bidding' || f.result === 'won')
const tabs = computed(() => [{ key: 'open', label: t('Open', '進行中') }, { key: 'toinv', label: t('To invoice', '請求書待ち') }, { key: 'closed', label: t('Closed or not won', '完了・不成立') }, { key: 'all', label: t('All', 'すべて') }])
const toInvoice = (f: any) => isOpen(f) && f.result === 'won' && pipelineOf(f, stagesOf(f), insideOf(f)).now === 'invoice'
const inTab = (f: any, k: string) => k === 'all' || (k === 'toinv' ? toInvoice(f) : (k === 'open') === isOpen(f))
const countOf = (k: string) => files.value.filter((f) => inTab(f, k)).length
const sort = ref('new')
const sorts = computed(() => [{ key: 'new', label: t('Newest first', '新しい順') }, { key: 'no_asc', label: t('JP number, low to high', 'JP番号 昇順') }, { key: 'no_desc', label: t('JP number, high to low', 'JP番号 降順') }, { key: 'bought_new', label: t('Purchase date, newest', '購入日 新しい順') }, { key: 'bought_old', label: t('Purchase date, oldest', '購入日 古い順') }, { key: 'due', label: t('Payment due, soonest', '支払期限 近い順') }, { key: 'car_asc', label: t('Car title, A to Z', '車名 A→Z') }, { key: 'car_desc', label: t('Car title, Z to A', '車名 Z→A') }])
const day = (iso: string) => new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' })
const buyType = (k: string) => (k === 'buy' ? t('One price buy', 'ワンプライス購入') : t('Bid won', '入札落札'))
const dueLate = (f: any) => !!f.auction_due && isOpen(f) && f.auction_due < new Date().toISOString().slice(0, 10)
const dated = (v: any) => (v ? String(v) : '')
const title = (f: any) => [f.brand, f.model, f.mfg_year].filter(Boolean).join(' ')
const cmp = (a: any, b: any) => String(a || '').localeCompare(String(b || ''), undefined, { numeric: true, sensitivity: 'base' })
const shown = computed(() => {
  const s = q.value.trim().toLowerCase()
  const list = files.value.filter((f) => inTab(f, tab.value) && (!s || [f.no, f.brand, f.model, f.party_name, partyOf(f), f.chassis_no, f.lot_no].some((v) => String(v || '').toLowerCase().includes(s))))
  const k = sort.value
  if (k === 'no_asc') return [...list].sort((a, b) => cmp(a.no, b.no))
  if (k === 'no_desc') return [...list].sort((a, b) => cmp(b.no, a.no))
  // files with no date go last, whichever way round
  const withDate = (key: string, asc: boolean) => [...list].sort((a, b) => { const x = dated(a[key]), y = dated(b[key]); if (!x || !y) return x ? -1 : y ? 1 : cmp(a.no, b.no); return (asc ? 1 : -1) * x.localeCompare(y) || cmp(a.no, b.no) })
  if (k === 'bought_new') return withDate('won_at', false)
  if (k === 'bought_old') return withDate('won_at', true)
  if (k === 'due') return withDate('auction_due', true)
  if (k === 'car_asc') return [...list].sort((a, b) => cmp(title(a), title(b)) || cmp(a.no, b.no))
  if (k === 'car_desc') return [...list].sort((a, b) => cmp(title(b), title(a)) || cmp(a.no, b.no))
  return list
})

async function load() {
  err.value = ''
  db.from('cif_rates').select('from_jpy,to_jpy,mode,value,active').order('from_jpy').then((r: any) => { guideRows.value = r.data || [] })
  const [f, u, p, dl] = await Promise.all([
    db.from('car_files').select('*').order('created_at', { ascending: false }).limit(1000),
    db.from('order_updates').select('*').not('file_id', 'is', null).limit(20000),
    db.rpc('japan_people'),
    db.rpc('jp_dealers'),
  ])
  const bad = [f, u, p].find((x) => x.error)
  if (bad) err.value = bad.error!.message
  db.from('car_progress').select('file_id,round,step').limit(20000).then((r: any) => { progress.value = r.error ? [] : r.data || [] })
  files.value = f.data || []; steps.value = u.data || []
  staff.value = (p.data as any)?.staff || []
  dealerErr.value = dl.error ? (/jp_dealers|schema cache/.test(dl.error.message) ? t('Run database file 99 first: the dealer list is not ready.', 'データベースファイル99を先に実行してください。') : dl.error.message) : ''
  dealers.value = (dl.data as any[]) || []
  loading.value = false
}

// ── a new order typed in by staff ──
const form = ref<any>(null), formErr = ref(''), busy = ref(false), byHand = ref(true)
const lotQ = ref(''), found = ref<any[]>([]), searched = ref(false)
const deposit = computed(() => (form.value ? depositJpy(form.value.dep_mode, form.value.dep_value, form.value.offer_jpy) : null))
const numOrNull = (v: unknown) => (v == null || v === '' ? null : Number(v))
const dealer = computed(() => dealers.value.find((x) => x.id === form.value?.dealer_id) || null)
const guide = computed(() => cifGuide(guideRows.value, form.value?.offer_jpy || null))
const above = computed(() => (guide.value && form.value?.cif_jpy != null ? form.value.cif_jpy - guide.value.jpy : null))
// a dealer's confirmed CIF fills the box, except where the table charges a percentage (one amount cannot stand for that). What was typed is left alone
let filled: number | null = null
watch(() => [form.value?.dealer_id, guide.value?.pct] as const, () => {
  const v = form.value
  if (!v) return
  const next = guide.value?.pct != null ? null : numOrNull(dealer.value?.cif_jpy)
  if (v.cif_jpy == null || v.cif_jpy === filled) v.cif_jpy = filled = next
})
function openNew() {
  filled = null
  form.value = { lot_id: null, brand: '', model: '', mfg_year: '', chassis_no: '', engine_no: '', auction_house: '', lot_no: '', auction_date: '', grade: '', color: '', mileage_km: null,
    source: 'whatsapp', salesperson_id: staff.value.some((s) => s.id === user.value?.id) ? user.value!.id : null, dealer_id: null, offer_jpy: null, deal_basis: 'bid_plus_fixed', sees_won_price: false, dep_mode: 'percent', dep_value: null, cif_jpy: null, keep_cif: true, bought: '', note: '' }
  formErr.value = ''; byHand.value = true; lotQ.value = ''; found.value = []; searched.value = false
}
function typeByHand() { byHand.value = true; form.value.lot_id = null }
let timer: ReturnType<typeof setTimeout> | null = null
function searchLots() {
  if (timer) clearTimeout(timer)
  searched.value = false
  timer = setTimeout(async () => {
    // letters, numbers, spaces and dashes only: anything else would change the meaning of the search sent to the database
    const words = lotQ.value.replace(/[^\p{L}\p{N} -]/gu, ' ').trim().split(/\s+/).filter(Boolean).slice(0, 3)
    if (words.join('').length < 2) { found.value = []; return }
    let query = db.from('lots').select('id,brand,model,mfg_year,grade,color,chassis_no,mileage_km,venue,lot_no,auction_date')
    for (const w of words) query = query.or(`brand.ilike.%${w}%,model.ilike.%${w}%,lot_no.ilike.%${w}%`)
    const r = await query.order('auction_date', { ascending: false }).limit(12)
    if (r.error) formErr.value = r.error.message
    found.value = r.data || []; searched.value = true
  }, 350)
}
function useLot(l: any) {
  Object.assign(form.value, { lot_id: l.id, brand: l.brand || '', model: l.model || '', mfg_year: l.mfg_year || '', grade: l.grade || '', color: l.color || '', chassis_no: l.chassis_no || '',
    mileage_km: l.mileage_km ?? null, auction_house: l.venue || '', lot_no: l.lot_no != null ? String(l.lot_no) : '', auction_date: l.auction_date || '' })
  found.value = []; lotQ.value = ''; searched.value = false
}
// a registered dealer brings their own agreement: do they see the winning price, and their deposit percentage
function pickDealer() {
  const d = dealers.value.find((x) => x.id === form.value.dealer_id)
  form.value.sees_won_price = d?.sees_won_price === true; form.value.dep_value = null; form.value.keep_cif = d?.cif_jpy == null
  if (d?.deposit_pct != null) { form.value.dep_mode = 'percent'; form.value.dep_value = Number(d.deposit_pct) }
}
async function save() {
  const v = form.value
  const d = dealers.value.find((x) => x.id === v.dealer_id)
  const stock = v.source === 'stock'
  const name = stock ? 'PAW-J stock' : d ? d.name : ''
  const year = String(v.mfg_year || '').trim()
  formErr.value = !v.brand.trim() || !v.model.trim() ? t('Type the make and model', 'メーカーと車種を入力してください')
    : year && !(/^\d{4}$/.test(year) && +year >= 1950 && +year <= 2100) ? t('The year should be 4 digits', '年式は4桁で入力してください')
      : !name ? dealerErr.value || t('Choose the dealer', 'ディーラーを選択してください')
        : stock ? ''
        : !v.offer_jpy ? t('Type the dealer’s highest offer', 'ディーラーの上限額を入力してください')
          : v.dep_value != null && deposit.value == null ? t('Check the deposit', '手付金を確認してください')
            : v.cif_jpy == null || v.cif_jpy < 0 ? t('Confirm the CIF for this customer', 'このお客様のCIFを確定してください') : ''
  if (formErr.value) return
  busy.value = true
  const text = (x: string) => x.trim() || null
  const r = await db.from('car_files').insert({
    source: v.source, ...(stock && v.bought ? { purchase_type: v.bought } : {}), lot_id: v.lot_id, dealer_id: stock ? null : v.dealer_id, party_name: name, party_phone: stock ? null : d?.phone || null, salesperson_id: v.salesperson_id,
    brand: v.brand.trim(), model: v.model.trim(), mfg_year: year ? +year : null, grade: text(v.grade), color: text(v.color), chassis_no: text(v.chassis_no), ...(text(v.engine_no || '') ? { engine_no: text(v.engine_no) } : {}), mileage_km: v.mileage_km,
    auction_house: text(v.auction_house), lot_no: text(v.lot_no), auction_date: v.auction_date || null,
    offer_jpy: stock ? null : v.offer_jpy, deal_basis: stock ? 'bid_plus_fixed' : v.deal_basis, sees_won_price: stock ? false : v.sees_won_price, deposit_jpy: stock ? null : deposit.value, cif_charge_jpy: stock ? null : v.cif_jpy, note: text(v.note),
  }).select('id').single()
  if (r.error) { busy.value = false; formErr.value = r.error.message; return }
  let notKept = ''
  if (!stock && isStaff.value && d?.ap_id && v.keep_cif && v.cif_jpy !== numOrNull(d.cif_jpy)) {
    const k = await db.rpc('dealer_cif_set', { p_ap: d.ap_id, p_cif: v.cif_jpy })
    if (k.error) notKept = k.error.message
  }
  busy.value = false
  form.value = null
  if (notKept) { await load(); err.value = t('The order is saved, but the dealer’s CIF was not: ', '受注は保存しましたが、ディーラーのCIFは保存できませんでした: ') + notKept; return }
  await navigateTo(`/japan/${(r.data as any).id}`)
}

onMounted(load)
</script>

<style scoped>
.file { display: flex; justify-content: space-between; gap: 12px; align-items: flex-start; }
.file:hover { border-color: var(--ac); }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.grid2 .f { margin-top: 0; }
.overlay { position: fixed; inset: 0; background: rgba(0, 0, 0, .6); display: grid; place-items: center; z-index: 20; padding: 16px; overflow: auto; }
.dialog { background: var(--s1); border: 1px solid var(--line); border-radius: var(--r); padding: 20px; width: 100%; max-width: 640px; display: grid; grid-template-columns: minmax(0, 1fr); gap: 14px; max-height: calc(100vh - 32px); overflow: auto; }
.dialog .f { margin-top: 0; }
.cif { display: grid; gap: 8px; border: 1px solid var(--line); border-radius: 10px; padding: 12px; }
.side2 { text-align: right; flex: none; display: grid; gap: 4px; justify-items: end; }
.found { display: grid; gap: 4px; max-height: 220px; overflow-y: auto; }
.found button { text-align: left; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; cursor: pointer; color: inherit; }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } .file { flex-direction: column; } .side2 { text-align: left; justify-items: start; } }
/* three columns that line up from one car to the next; on a phone they sit one under another, labels in a column */
.dates { display: grid; grid-template-columns: 11rem 11rem 11rem; gap: 2px 16px; color: var(--mu); margin: 3px 0; }
.dates span { display: flex; flex-direction: column; min-width: 0; line-height: 1.25; }
.dates i { font-style: normal; font-size: 11px; }
.dates b { color: var(--tx); font-weight: 600; }
@media (max-width: 760px) { .dates { grid-template-columns: 1fr; } .dates span { flex-direction: row; gap: 8px; } .dates i { flex: 0 0 6.5rem; font-size: inherit; } }
.dates .late, .dates .late b { color: var(--bad); }
</style>
