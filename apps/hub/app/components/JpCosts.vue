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
        <select v-model="adding" class="addsel" :aria-label="t('Add a cost', '費用を追加')" @change="addLine"><option value="">{{ t('+ Add a cost ...', '+ 費用を追加 ...') }}</option><option v-for="i2 in items" :key="i2.key" :value="i2.key">{{ item(i2.key, i2.label) }}</option><option value="_other">{{ t('Something else ...', 'その他 ...') }}</option></select>
        <button type="button" class="btn sm" :disabled="busy" @click="fill">{{ t('Fill from the rates', '料金表から入力') }}</button>
      </div>

      <div class="tw"><table class="t">
        <thead><tr>
          <th>{{ t('Cost', '費目') }}</th><th>{{ t('Paid to', '支払先') }}</th><th class="r">{{ t('Amount (¥)', '金額 (¥)') }}</th><th>{{ t('Refundable later (¥)', '還付予定 (¥)') }}</th>
          <th>{{ t('Status', '状態') }}</th><th>{{ t('Pay by', '支払期限') }}</th><th>{{ t('Paid on', '支払日') }}</th><th>{{ t('Invoice', '請求書') }}</th><th>{{ t('Receipt', '領収書') }}</th><th />
        </tr></thead>
        <tbody>
          <template v-for="g in groups" :key="g.key">
            <tr class="group"><td colspan="10">{{ g.label }}</td></tr>
            <tr v-if="g.key === 'car' && file.result === 'won' && Number(file.won_price_jpy) > 0" class="cost">
              <td :data-l="t('Cost', '費目')"><b>{{ t('Car price (winning price)', '車両代(落札価格)') }}</b></td>
              <td :data-l="t('Paid to', '支払先')">{{ file.auction_house || '—' }}</td>
              <td class="r" :data-l="t('Amount (¥)', '金額 (¥)')">{{ yen(file.won_price_jpy) }}</td>
              <td :data-l="t('Refundable later (¥)', '還付予定 (¥)')" class="muted">—</td>
              <td :data-l="t('Status', '状態')"><span class="status confirmed">{{ t('Confirmed', '確定') }}</span></td>
              <td :data-l="t('Pay by', '支払期限')"><input v-model="car.due" type="date" /></td>
              <td :data-l="t('Paid on', '支払日')"><input v-model="car.paid" type="date" :max="today" /></td>
              <td :data-l="t('Invoice', '請求書')" class="muted small">{{ t('Auction sheet is in Documents', 'オークション票は書類に') }}</td>
              <td :data-l="t('Receipt', '領収書')" class="muted">—</td><td />
            </tr>
            <tr v-for="l in g.lines" :key="l.uid" class="cost">
              <td :data-l="t('Cost', '費目')" class="name">
                <input :value="item(l.item_key, l.label)" :readonly="!!l.item_key" :placeholder="t('Name this cost', '費目名')" :aria-label="t('Cost', '費目')" @input="l.label = ($event.target as HTMLInputElement).value" />
              </td>
              <td :data-l="t('Paid to', '支払先')"><input v-model="l.party" :aria-label="t('Paid to', '支払先')" /></td>
              <td :data-l="t('Amount (¥)', '金額 (¥)')" class="r"><NumInput v-model="l.amount" negative :aria-label="t('Amount (¥)', '金額 (¥)')" @update:model-value="follow(l, $event)" /></td>
              <td :data-l="t('Refundable later (¥)', '還付予定 (¥)')">
                <NumInput v-model="l.refundable" :aria-label="t('Refundable later (¥)', '還付予定 (¥)')" />
                <div v-if="l.refundable" class="refund">
                  <select v-model="l.refund_status" :aria-label="t('Refund status', '還付の状態')"><option value="waiting">{{ t('Waiting', '還付待ち') }}</option><option value="returned">{{ t('Came back', '還付済み') }}</option><option value="lost">{{ t('Will not come back', '戻らない') }}</option></select>
                  <input v-if="l.refund_status === 'waiting'" v-model="l.refund_expected" type="date" :title="t('Expected back on', '還付予定日')" />
                  <input v-if="l.refund_status === 'returned'" v-model="l.refund_received" type="date" :max="today" :title="t('Came back on', '還付日')" />
                  <span v-if="l.refund_status === 'lost'" class="small muted">{{ t('counted as a cost', '費用に計上') }}</span>
                </div>
              </td>
              <td :data-l="t('Status', '状態')"><select v-model="l.status" :class="l.status"><option value="estimate">{{ t('Estimate', '概算') }}</option><option value="confirmed">{{ t('Confirmed', '確定') }}</option></select></td>
              <td :data-l="t('Pay by', '支払期限')"><input v-model="l.due" type="date" :aria-label="t('Pay by', '支払期限')" /><span v-if="!l.due" class="small muted">{{ t('Not set', '未設定') }}</span></td>
              <td :data-l="t('Paid on', '支払日')"><input v-model="l.paid" type="date" :max="today" :aria-label="t('Paid on', '支払日')" /></td>
              <td :data-l="t('Invoice', '請求書')"><JpDropFile :cost-id="l.id" kind="invoice" :files="filesOf(l.id, 'invoice')" @changed="loadFiles" /></td>
              <td :data-l="t('Receipt', '領収書')"><JpDropFile :cost-id="l.id" kind="receipt" :files="filesOf(l.id, 'receipt')" @changed="loadFiles" /></td>
              <td class="x"><button type="button" class="btn ghost sm rm" :aria-label="t('Remove', '削除') + ' ' + item(l.item_key, l.label)" @click="remove(l)">×</button></td>
            </tr>
          </template>
          <tr v-if="!lines.length"><td colspan="10" class="muted" style="padding: 14px 8px">{{ t('No costs yet. Add one above, or fill them from the rates.', '費用はまだありません。上から追加するか、料金表から入力してください。') }}</td></tr>
        </tbody>
      </table></div>

      <div class="grid2">
        <label class="f">{{ t('Port of loading', '積出港') }}<input v-model="port" list="jp-ports" /></label>
        <label class="f">{{ t('Logistics company', '物流業者') }}<select v-model="company"><option value="">{{ t('Cheapest', '最安') }}</option><option v-for="x in quote.companies" :key="x.party" :value="x.party">{{ x.party }} · {{ yen(x.totalJpy) }}</option></select></label>
      </div>
      <datalist id="jp-ports"><option v-for="p in ports" :key="p" :value="p" /></datalist>
      <div class="row wrap act">
        <button type="button" class="btn pri" :disabled="busy" @click="save">{{ busy ? t('Saving ...', '保存中 ...') : t('Save costs', '費用を保存') }}</button>
        <span v-if="msg" class="okmsg">{{ msg }}</span>
      </div>

      <div class="legend small muted">
        <div><b>{{ t('Refundable later', '還付予定') }}</b>: {{ t('money we get back later (for example consumption tax). It is not counted as a cost until we know it will not come back.', '後で戻るお金(例:消費税)。戻らないと分かるまで費用に含めません。') }}</div>
        <div><b>{{ t('Estimate / Confirmed', '概算 / 確定') }}</b>: {{ t('Estimate is a guess. Confirmed means the amount is on the supplier’s real invoice.', '概算は見込み額、確定は業者の請求書の金額です。') }}</div>
        <div><b>{{ t('Pay by / Paid on', '支払期限 / 支払日') }}</b>: {{ t('the date we must pay, and the day we paid. “Not set” means no date has been entered.', '支払うべき日と実際に支払った日。「未設定」は日付が未入力です。') }}</div>
        <div><b>{{ t('Invoice / Receipt', '請求書 / 領収書') }}</b>: {{ t('drag a file onto the box, or click it. It is kept privately for staff and is never shown to the dealer.', 'ファイルをドラッグするかクリックして添付します。社内専用で、ディーラーには表示されません。') }}</div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { exportEstimate, pickRate, type Rate } from '@aim/core'

const props = defineProps<{ file: any }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t, item, yen, today: todayFn } = useJp()
const today = todayFn()

const lines = ref<any[]>([]), saved = ref<any[]>([]), items = ref<any[]>([]), rates = ref<Rate[]>([]), costFiles = ref<any[]>([])
const busy = ref(false), msg = ref(''), err = ref(''), adding = ref(''), company = ref(''), port = ref('')
const car = reactive<{ due: string; paid: string }>({ due: '', paid: '' })

let uid = 0
const dstr = (v: unknown) => (v ? String(v).slice(0, 10) : '')
const toLine = (r: any) => ({
  uid: ++uid, id: r.id, item_key: r.item_key, label: r.label, amount: Number(r.amount_jpy), was: Number(r.amount_jpy), refundable: Number(r.refundable_jpy) || null, status: r.status, party: r.party || '',
  refund_status: r.refund_status || 'waiting', refund_expected: dstr(r.refund_expected), refund_received: dstr(r.refund_received), due: dstr(r.due_on), paid: dstr(r.paid_on),
})
const isRefundItem = (key: string | null) => items.value.find((i) => i.key === key)?.kind === 'refundable'
// a line that is all refund (consumption tax, recycle fee ...): "refundable later" follows the amount until it is typed differently
function follow(l: any, v: number | null) { if (isRefundItem(l.item_key) && (l.refundable == null || l.refundable === l.was)) l.refundable = v; l.was = v }

// ── grouped by when the cost happens, in the order the work happens ──
const GROUPS: { key: string; en: string; ja: string; keys: string[] }[] = [
  { key: 'car', en: 'Car and auction', ja: '車両・オークション', keys: ['auction_fee', 'sst', 'recycling', 'auto_tax'] },
  { key: 'inland', en: 'Inland and port', ja: '陸送・港', keys: ['land_transport', 'port_charges', 'deregistration', 'export_handling', 'customs_inspection', 'inspection_attendance', 'vessel_loading', 'radiation', 'accessories_transfer', 'plate_postage', 'handling'] },
  { key: 'ship', en: 'Shipping', ja: '海上輸送', keys: ['ocean_freight', 'insurance'] },
  { key: 'bank', en: 'Bank and documents', ja: '銀行・書類', keys: ['bank_my', 'bank_jp', 'document'] },
  { key: 'other', en: 'Other', ja: 'その他', keys: [] },
]
const groupOf = (l: any) => GROUPS.find((g) => g.keys.includes(l.item_key))?.key || 'other'
const rank = (l: any) => { const i = items.value.find((x) => x.key === l.item_key); return i ? Number(i.sort) : 999 }
const groups = computed(() => GROUPS.map((g) => ({
  key: g.key, label: t(g.en, g.ja),
  lines: lines.value.filter((l) => groupOf(l) === g.key).sort((a, b) => rank(a) - rank(b) || a.uid - b.uid),
})).filter((g) => g.lines.length || (g.key === 'car' && props.file.result === 'won' && Number(props.file.won_price_jpy) > 0)))

const carPrice = computed(() => (props.file.result === 'won' ? Number(props.file.won_price_jpy) || 0 : 0))
const total = computed(() => carPrice.value + saved.value.reduce((s, l) => s + (Number(l.amount) || 0), 0))
const refundable = computed(() => saved.value.reduce((s, l) => s + (l.refund_status === 'lost' ? 0 : Number(l.refundable) || 0), 0))
const toPay = computed(() => (props.file.auction_paid_on || !carPrice.value ? 0 : carPrice.value) + saved.value.filter((l) => !l.paid && Number(l.amount) > 0).reduce((s, l) => s + Number(l.amount), 0))

// ── the rates: usual costs filled in, the port and the logistics company ──
const quote = computed(() => exportEstimate(rates.value, props.file.auction_house || null, port.value || null, today))
const ports = computed(() => [...new Set(rates.value.map((r) => String(r.port || '').trim()).filter(Boolean))])
function newLine(key: string | null, label: string, amount: number | null = null, party = '') {
  return { uid: ++uid, id: null, item_key: key, label, amount, was: amount, refundable: key && isRefundItem(key) ? amount : null, status: 'estimate', party, refund_status: 'waiting', refund_expected: '', refund_received: '', due: '', paid: '' }
}
const LOGISTICS = ['land_transport', 'port_charges']
const chosen = () => company.value || quote.value.companies[0]?.party || null
function rateFor(key: string) {
  const party = LOGISTICS.includes(key) ? chosen() : null
  if (LOGISTICS.includes(key) && !party) return null
  return pickRate(rates.value, key, props.file.auction_house || null, today, party, port.value || null)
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
  msg.value = added ? t(`${added} cost(s) added. Press Save costs.`, `${added}件追加しました。「費用を保存」を押してください。`) : t('The rates have nothing new for this car.', 'この車両に追加できる料金はありません。')
}
async function remove(l: any) {
  if (l.id && !await askYes(t('Remove this cost? Its invoice and receipt files are removed too.', 'この費用を削除しますか?添付の請求書・領収書も削除されます。'), { title: t('Remove cost', '費用を削除'), ok: t('Remove', '削除'), cancel: t('Keep', '残す'), danger: true })) return
  lines.value.splice(lines.value.indexOf(l), 1)
}

async function save() {
  const bad = lines.value.find((l) => !l.item_key && !String(l.label || '').trim())
  if (bad) { err.value = t('Name every cost line', '費目名を入力してください'); return }
  const future = [...lines.value.map((l) => l.paid), car.paid].find((d) => d && d > today)
  if (future) { err.value = t('A paid date cannot be in the future', '支払日に未来の日付は指定できません'); return }
  busy.value = true; err.value = ''; msg.value = ''
  try {
    const f = props.file
    const gone = saved.value.map((l) => l.id).filter((id) => !lines.value.some((l) => l.id === id))
    if (gone.length) {
      const old = costFiles.value.filter((x) => gone.includes(x.cost_id))
      for (const x of old) await dropStored(x.path)
      const d = await db.from('order_costs').delete().in('id', gone); if (d.error) throw d.error
    }
    for (const l of lines.value) {
      const row = {
        item_key: l.item_key, label: String(l.label || '').trim(), amount_jpy: Number(l.amount) || 0, refundable_jpy: Number(l.refundable) || 0, status: l.status, party: String(l.party || '').trim() || null,
        refund_status: l.refundable ? l.refund_status : 'waiting', refund_expected: l.refundable && l.refund_status === 'waiting' ? l.refund_expected || null : null,
        refund_received: l.refundable && l.refund_status === 'returned' ? l.refund_received || null : null, due_on: l.due || null, paid_on: l.paid || null, updated_at: new Date().toISOString(),
      }
      const r = l.id ? await db.from('order_costs').update(row).eq('id', l.id) : await db.from('order_costs').insert({ ...row, file_id: f.id }).select('id').single()
      if (r.error) throw r.error
      if (!l.id && (r as any).data) l.id = (r as any).data.id
    }
    if ((car.due || null) !== (dstr(f.auction_due) || null) || (car.paid || null) !== (dstr(f.auction_paid_on) || null)) {
      const c = await db.rpc('jp_pay_set', { p_kind: 'car', p_id: f.id, p_due: car.due || null, p_paid_on: car.paid || null, p_ref: null })
      if (c.error) throw c.error
    }
    if ((port.value.trim() || null) !== (f.export_port || null)) { const p = await db.from('car_files').update({ export_port: port.value.trim() || null }).eq('id', f.id); if (p.error) throw p.error }
    await load()
    msg.value = t('Saved', '保存しました'); emit('changed')
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}

// ── the invoice and the receipt files ──
const filesOf = (id: string | null, kind: string) => (id ? costFiles.value.filter((x) => x.cost_id === id && x.kind === kind) : [])
async function loadFiles() {
  const ids = lines.value.map((l) => l.id).filter(Boolean)
  if (!ids.length) { costFiles.value = []; return }
  const r = await db.from('cost_files').select('*').in('cost_id', ids).order('created_at')
  costFiles.value = r.error ? [] : r.data || []      // before database file 100 there is nothing to show
}
async function dropStored(path: string) {
  try {
    const { data } = await db.auth.getSession()
    const base = (useRuntimeConfig().public as any).filesUrl || 'https://files.paw-j.com'
    await fetch(`${base}/f/${path}`, { method: 'DELETE', headers: { authorization: `Bearer ${data.session?.access_token}` } })
  } catch { /* the database row is what counts; a stray file in the store is harmless and private */ }
}

async function load() {
  const [c, i, r] = await Promise.all([db.from('order_costs').select('*').eq('file_id', props.file.id).order('updated_at'), db.from('cost_items').select('*').order('sort'), db.from('rate_card').select('*').limit(2000)])
  const bad = c.error || i.error || r.error
  if (bad) { err.value = bad.message; return }
  items.value = i.data || []; rates.value = ((r.data || []) as any[]).map((x) => ({ ...x, amount_jpy: Number(x.amount_jpy) }))
  saved.value = (c.data || []).map(toLine); lines.value = (c.data || []).map(toLine)
  const f = props.file
  port.value = f.export_port || ''; car.due = dstr(f.auction_due); car.paid = dstr(f.auction_paid_on)
  await loadFiles()
}
onMounted(load)
</script>

<style scoped>
.tw { overflow-x: auto; max-width: 100%; }
.grid { display: grid; gap: 14px; grid-template-columns: minmax(0, 1fr); }
.sum { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; }
.tile { background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 10px 14px; }
.tile small { color: var(--mu); display: block; } .tile b { font-size: 18px; }
.head { gap: 8px; margin-bottom: 8px; align-items: center; }
.addsel { width: auto; min-width: 180px; }
.t { width: 100%; border-collapse: collapse; }
.t th { text-align: left; color: var(--mu); font-weight: 500; font-size: 12px; padding: 8px 6px; border-bottom: 1px solid var(--line); white-space: nowrap; }
.t td { padding: 9px 6px; border-bottom: 1px solid var(--line); vertical-align: top; }
.t .r { text-align: right; }
.t td input, .t td select { width: 100%; min-width: 84px; }
.t td.name input { min-width: 150px; }
.t tr.cost:hover td { background: var(--s2); }
.group td { background: var(--s2); color: var(--mu); font-size: 11.5px; letter-spacing: .06em; text-transform: uppercase; padding: 6px 8px; }
.refund { display: grid; gap: 4px; margin-top: 4px; }
.status { font-size: 12px; padding: 2px 9px; border-radius: 99px; border: 1px solid var(--line); background: var(--s2); }
.status.confirmed { color: var(--ok); border-color: #245a3b; background: #12261b; }
select.confirmed { color: var(--ok); } select.estimate { color: var(--warn); }
.btn.sm, .btn.pri { transition: all .18s; }
.btn:not(:disabled):hover { background: var(--ac); border-color: var(--ac); color: #fff; transform: translateY(-1px); box-shadow: 0 4px 14px rgba(255, 107, 53, .28); }
.btn.pri { background: var(--ac); border-color: var(--ac); color: #fff; }
.rm { padding: 4px 10px; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-top: 14px; }
.grid2 .f { margin-top: 0; }
.act { gap: 8px; margin-top: 12px; justify-content: flex-start; align-items: center; }
.legend { margin-top: 14px; display: grid; gap: 4px; }
@media (max-width: 900px) {
  .sum { grid-template-columns: 1fr 1fr; }
  .t thead { display: none; }
  .t, .t tbody, .t tr, .t td { display: block; width: 100%; }
  .t tr.cost { background: var(--s2); border: 1px solid var(--line); border-radius: 12px; padding: 8px 12px; margin-bottom: 10px; }
  .t td { border: 0; padding: 5px 0; display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; text-align: right; }
  .t td::before { content: attr(data-l); color: var(--mu); font-size: 12px; flex: none; padding-top: 8px; }
  .t td.name::before, .t td.x::before { content: none; }
  .t td input, .t td select { width: 62%; min-width: 0; } .t td.name input { width: 100%; font-weight: 600; }
  .t td > * { max-width: 100%; }
  .group td { display: block; border-radius: 8px; margin: 10px 0 6px; } .group td::before { content: none; }
  .grid2 { grid-template-columns: 1fr; }
}
</style>
