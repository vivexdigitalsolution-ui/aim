<template>
  <div>
    <div class="row wrap" style="justify-content: space-between; gap: 10px">
      <h1>{{ t('Japan car files', '日本輸出 車両ファイル') }}</h1>
      <JpLang />
    </div>
    <p class="sub">{{ t('One file for each car, from our system or typed in by hand. A won bid gets its file by itself.', '車両1台につき1ファイル。システムの入札でも手入力でも管理できます。落札した入札は自動でファイルになります。') }}</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px; justify-content: flex-start">
      <span v-for="x in tabs" :key="x.key" class="chip tag" :class="{ on: tab === x.key }" @click="tab = x.key">{{ x.label }} <small>{{ countOf(x.key) }}</small></span>
      <span class="grow" />
      <input v-model="q" :placeholder="t('Search car, dealer, number', '車両・ディーラー・番号で検索')" style="max-width: 260px" />
      <button class="btn" @click="openNew">{{ t('New order', '新規受注') }}</button>
    </div>

    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted">{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
    <div v-else class="grid">
      <NuxtLink v-for="f in shown" :key="f.id" :to="`/japan/${f.id}`" class="card file">
        <div style="min-width: 0">
          <b>{{ [f.brand, f.model, f.mfg_year].filter(Boolean).join(' ') }}</b>
          <div class="muted small">{{ [f.no, source(f.source), f.auction_house, f.lot_no ? t('lot ', '出品番号 ') + f.lot_no : null, f.chassis_no].filter(Boolean).join(' · ') }}</div>
          <div class="small">{{ f.party_name }}<span v-if="nameOf(f.salesperson_id)" class="muted"> · {{ t('Sales', '営業') }}: {{ nameOf(f.salesperson_id) }}</span></div>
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
          <label class="f">{{ t('Auction house or seller', 'オークション会場・仕入先') }}<input v-model="form.auction_house" /></label>
          <label class="f">{{ t('Lot number', '出品番号') }}<input v-model="form.lot_no" /></label>
          <label class="f">{{ t('Auction date', '開催日') }}<input v-model="form.auction_date" type="date" /></label>
          <label class="f">{{ t('Grade', '評価点') }}<input v-model="form.grade" /></label>
          <label class="f">{{ t('Colour', '色') }}<input v-model="form.color" /></label>
          <label class="f">{{ t('Mileage (km)', '走行距離 (km)') }}<NumInput v-model="form.mileage_km" /></label>
        </div>

        <div class="grid2">
          <label class="f">{{ t('Order came from', '受注経路') }}<select v-model="form.source"><option v-for="k in ['whatsapp', 'phone', 'other']" :key="k" :value="k">{{ source(k) }}</option></select></label>
          <label class="f">{{ t('Salesperson', '営業担当') }}<select v-model="form.salesperson_id"><option :value="null">—</option><option v-for="s in staff" :key="s.id" :value="s.id">{{ personName(s) }}</option></select></label>
          <label class="f" style="grid-column: 1 / -1">{{ t('Dealer', 'ディーラー') }}<select v-model="form.ap_id" @change="pickDealer"><option :value="null">{{ t('Not in our system', 'システム未登録') }}</option><option v-for="d in dealers" :key="d.id" :value="d.id">{{ personName(d, true) }}</option></select></label>
          <template v-if="!form.ap_id">
            <label class="f">{{ t('Name', '名前') }}<input v-model="form.party_name" /></label>
            <label class="f">{{ t('Phone', '電話番号') }}<input v-model="form.party_phone" inputmode="tel" /></label>
          </template>
          <label class="f">{{ t('Dealer’s highest offer (¥)', 'ディーラー上限額 (¥)') }}<NumInput v-model="form.offer_jpy" /></label>
          <label class="f">{{ t('The offer is', '上限額の条件') }}<select v-model="form.deal_basis"><option value="bid_plus_fixed">{{ t('Excluding CIF', 'CIF別') }}</option><option value="cif">{{ t('Including CIF', 'CIF込み') }}</option></select></label>
          <label class="f">{{ t('Deposit type', '手付金の方式') }}<select v-model="form.dep_mode"><option value="percent">{{ t('Percent of the offer', '上限額に対する割合 (%)') }}</option><option value="fixed">{{ t('Fixed ¥', '定額 ¥') }}</option></select></label>
          <label class="f">{{ form.dep_mode === 'percent' ? t('Deposit (%)', '手付金 (%)') : t('Deposit (¥)', '手付金 (¥)') }}<NumInput :key="form.dep_mode" v-model="form.dep_value" :decimal="form.dep_mode === 'percent'" /></label>
        </div>
        <div class="small muted">{{ t('Deposit asked', '手付金額') }}: <b>{{ yen(deposit) }}</b></div>
        <label class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="form.sees_won_price" type="checkbox" style="width: auto; height: auto" /> {{ t('The dealer sees the final winning price and pays it', 'ディーラーに落札価格を開示し、その金額で請求する') }}</label>
        <label class="f">{{ t('Note (staff only)', 'メモ(社内のみ)') }}<textarea v-model="form.note" rows="2" /></label>
        <div v-if="formErr" class="err">{{ formErr }}</div>
        <div><button class="btn" :disabled="busy" @click="save">{{ t('Save order', '受注を保存') }}</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { pipelineOf, depositJpy } from '@aim/core'

const db = useDb()
const { user } = useAuth()
const { t, source, standing } = useJp()
const files = ref<any[]>([]), steps = ref<any[]>([]), staff = ref<any[]>([]), dealers = ref<any[]>([])
const loading = ref(true), err = ref(''), tab = ref('open'), q = ref('')
const yen = (v: unknown) => (v == null || v === '' ? '—' : '¥' + Math.round(Number(v)).toLocaleString('en-US'))
const personName = (p: any, company = false) => (company ? p.company_name || p.contact_name : p.contact_name || p.company_name) || p.email
const nameOf = (id: string | null) => { const p = staff.value.find((s) => s.id === id); return p ? personName(p) : '' }

const stagesOf = (f: any) => steps.value.filter((s) => s.file_id === f.id).map((s) => s.stage)
const where = (f: any) => standing(f, pipelineOf(f, stagesOf(f)).now)
const isOpen = (f: any) => !f.closed_at && (f.result === 'bidding' || f.result === 'won')
const tabs = computed(() => [{ key: 'open', label: t('Open', '進行中') }, { key: 'closed', label: t('Closed or not won', '完了・不成立') }, { key: 'all', label: t('All', 'すべて') }])
const inTab = (f: any, k: string) => k === 'all' || (k === 'open') === isOpen(f)
const countOf = (k: string) => files.value.filter((f) => inTab(f, k)).length
const shown = computed(() => {
  const s = q.value.trim().toLowerCase()
  return files.value.filter((f) => inTab(f, tab.value) && (!s || [f.no, f.brand, f.model, f.party_name, f.chassis_no, f.lot_no].some((v) => String(v || '').toLowerCase().includes(s))))
})

async function load() {
  err.value = ''
  const [f, u, p] = await Promise.all([
    db.from('car_files').select('*').order('created_at', { ascending: false }).limit(1000),
    db.from('order_updates').select('file_id,stage').not('file_id', 'is', null).limit(20000),
    db.from('profiles').select('id,role,status,company_name,contact_name,email,phone').in('role', ['admin', 'staff', 'ap_holder']).limit(5000),
  ])
  const bad = [f, u, p].find((x) => x.error)
  if (bad) err.value = bad.error!.message
  files.value = f.data || []; steps.value = u.data || []
  const people = (p.data || []).filter((x: any) => x.status === 'active')
  staff.value = people.filter((x: any) => x.role === 'admin' || x.role === 'staff')
  dealers.value = people.filter((x: any) => x.role === 'ap_holder').sort((a: any, b: any) => personName(a, true).localeCompare(personName(b, true)))
  loading.value = false
}

// ── a new order typed in by staff ──
const form = ref<any>(null), formErr = ref(''), busy = ref(false), byHand = ref(true)
const lotQ = ref(''), found = ref<any[]>([]), searched = ref(false)
const deposit = computed(() => (form.value ? depositJpy(form.value.dep_mode, form.value.dep_value, form.value.offer_jpy) : null))
function openNew() {
  form.value = { lot_id: null, brand: '', model: '', mfg_year: '', chassis_no: '', auction_house: '', lot_no: '', auction_date: '', grade: '', color: '', mileage_km: null,
    source: 'whatsapp', salesperson_id: user.value?.id || null, ap_id: null, party_name: '', party_phone: '', offer_jpy: null, deal_basis: 'bid_plus_fixed', sees_won_price: false, dep_mode: 'percent', dep_value: null, note: '' }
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
async function pickDealer() {
  const id = form.value.ap_id
  form.value.sees_won_price = false; form.value.dep_value = null
  if (!id) return
  const [a, b] = await Promise.all([
    db.from('dealer_terms').select('sees_won_price').eq('ap_id', id).maybeSingle(),
    db.from('dealer_money').select('deposit_pct').eq('ap_id', id).maybeSingle(),
  ])
  if (!form.value || form.value.ap_id !== id) return
  form.value.sees_won_price = a.data?.sees_won_price === true
  if (b.data?.deposit_pct != null) { form.value.dep_mode = 'percent'; form.value.dep_value = Number(b.data.deposit_pct) }
}
async function save() {
  const v = form.value
  const d = dealers.value.find((x) => x.id === v.ap_id)
  const name = d ? personName(d, true) : v.party_name.trim()
  const year = String(v.mfg_year || '').trim()
  formErr.value = !v.brand.trim() || !v.model.trim() ? t('Type the make and model', 'メーカーと車種を入力してください')
    : year && !(/^\d{4}$/.test(year) && +year >= 1950 && +year <= 2100) ? t('The year should be 4 digits', '年式は4桁で入力してください')
      : !name ? t('Choose the dealer or type their name', 'ディーラーを選ぶか名前を入力してください')
        : !v.offer_jpy ? t('Type the dealer’s highest offer', 'ディーラーの上限額を入力してください')
          : v.dep_value != null && deposit.value == null ? t('Check the deposit', '手付金を確認してください') : ''
  if (formErr.value) return
  busy.value = true
  const text = (x: string) => x.trim() || null
  const r = await db.from('car_files').insert({
    source: v.source, lot_id: v.lot_id, ap_id: v.ap_id, party_name: name, party_phone: d ? d.phone || null : text(v.party_phone), salesperson_id: v.salesperson_id,
    brand: v.brand.trim(), model: v.model.trim(), mfg_year: year ? +year : null, grade: text(v.grade), color: text(v.color), chassis_no: text(v.chassis_no), mileage_km: v.mileage_km,
    auction_house: text(v.auction_house), lot_no: text(v.lot_no), auction_date: v.auction_date || null,
    offer_jpy: v.offer_jpy, deal_basis: v.deal_basis, sees_won_price: v.sees_won_price, deposit_jpy: deposit.value, note: text(v.note),
  }).select('id').single()
  busy.value = false
  if (r.error) { formErr.value = r.error.message; return }
  form.value = null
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
.side2 { text-align: right; flex: none; display: grid; gap: 4px; justify-items: end; }
.found { display: grid; gap: 4px; max-height: 220px; overflow-y: auto; }
.found button { text-align: left; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; cursor: pointer; color: inherit; }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } .file { flex-direction: column; } .side2 { text-align: left; justify-items: start; } }
</style>
