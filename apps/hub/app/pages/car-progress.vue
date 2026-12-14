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
    </div>

    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
    <div v-else class="grid">
      <NuxtLink v-for="f in shown" :key="f.id" :to="`/japan/${f.id}`" class="card file">
        <div style="min-width: 0">
          <b>{{ [f.brand, f.model, f.grade, f.mfg_year].filter(Boolean).join(' ') }}</b>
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

  </div>
</template>

<script setup lang="ts">
import { pipelineOf, isStockFree } from '@aim/core'

const db = useDb()
const { t, source, standing, yen, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const files = ref<any[]>([]), steps = ref<any[]>([]), staff = ref<any[]>([])
const loading = ref(true), err = ref(''), tab = ref('open'), q = ref('')
const nameOf = (id: string | null) => staff.value.find((s) => s.id === id)?.name || ''

const progress = ref<any[]>([])
const stagesOf = (f: any) => steps.value.filter((s) => s.file_id === f.id && (s.round ?? 1) === (f.round ?? 1)).map((s) => s.stage)
const insideOf = (f: any) => progress.value.filter((p) => p.file_id === f.id && p.round === (f.round ?? 1)).map((p) => p.step)
const where = (f: any) => standing(f, pipelineOf(f, stagesOf(f), insideOf(f)).now)
const isOpen = (f: any) => !f.closed_at && (f.result === 'bidding' || f.result === 'won')
const tabs = computed(() => [{ key: 'open', label: t('Open', '進行中') }, { key: 'toinv', label: t('To invoice', '請求書待ち') }, { key: 'closed', label: t('Closed or not won', '完了・不成立') }, { key: 'all', label: t('All', 'すべて') }])
const toInvoice = (f: any) => isOpen(f) && f.result === 'won' && !isStockFree(f) && !insideOf(f).includes('invoice')
const inTab = (f: any, k: string) => k === 'all' || (k === 'toinv' ? toInvoice(f) : (k === 'open') === isOpen(f))
const countOf = (k: string) => files.value.filter((f) => inTab(f, k)).length
const sort = ref('new')
const sorts = computed(() => [{ key: 'new', label: t('Newest first', '新しい順') }, { key: 'no_asc', label: t('JP number, low to high', 'JP番号 昇順') }, { key: 'no_desc', label: t('JP number, high to low', 'JP番号 降順') }, { key: 'bought_new', label: t('Purchase date, newest', '購入日 新しい順') }, { key: 'bought_old', label: t('Purchase date, oldest', '購入日 古い順') }, { key: 'due', label: t('Payment due, soonest', '支払期限 近い順') }, { key: 'car_asc', label: t('Car title, A to Z', '車名 A→Z') }, { key: 'car_desc', label: t('Car title, Z to A', '車名 Z→A') }])
const day = (iso: string) => new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' })
const buyType = (k: string) => (k === 'buy' ? t('One price buy', 'ワンプライス購入') : t('Bid won', '入札落札'))
const dueLate = (f: any) => !!f.auction_due && isOpen(f) && f.auction_due < new Date().toISOString().slice(0, 10)
const dated = (v: any) => (v ? String(v) : '')
const title = (f: any) => [f.brand, f.model, f.grade, f.mfg_year].filter(Boolean).join(' ')
const cmp = (a: any, b: any) => String(a || '').localeCompare(String(b || ''), undefined, { numeric: true, sensitivity: 'base' })
const shown = computed(() => {
  const s = q.value.trim().toLowerCase()
  const list = files.value.filter((f) => inTab(f, tab.value) && (!s || [f.no, f.brand, f.model, f.grade, f.party_name, partyOf(f), f.chassis_no, f.lot_no].some((v) => String(v || '').toLowerCase().includes(s))))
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
  const [f, u, p] = await Promise.all([
    db.from('car_files').select('*').order('created_at', { ascending: false }).limit(1000),
    db.from('order_updates').select('*').not('file_id', 'is', null).limit(20000),
    db.rpc('japan_people'),
  ])
  const bad = [f, u, p].find((x) => x.error)
  if (bad) err.value = bad.error!.message
  db.from('car_progress').select('file_id,round,step').limit(20000).then((r: any) => { progress.value = r.error ? [] : r.data || [] })
  files.value = f.data || []; steps.value = u.data || []
  staff.value = (p.data as any)?.staff || []
  loading.value = false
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
