<template>
  <div>
    <JpNav />
    <div class="rfhead">
      <h1>{{ t('Refunds to come back', '還付管理') }}</h1>
      <NuxtLink to="/japan/refunds/receive" class="btn">{{ t('+ Record refund received', '+ 還付の入金を記録') }}</NuxtLink>
    </div>
    <p class="sub">{{ t('Consumption tax (tax office), recycle fee (JARC) and automobile tax (auction house). Mark each one when it is claimed. When the money comes, record it with its receipt; Accounts confirm it on Bank reconciliation.', '消費税(税務署)・リサイクル預託金(JARC)・自動車税(オークション会場)。申請したら記録し、入金があれば領収書を添えて登録してください。経理が銀行照合で確認します。') }}</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div class="row wrap" style="gap: 8px; margin-bottom: 12px; justify-content: flex-start">
      <button v-for="x in tabs" :key="x.key" type="button" class="chip tag rftab" :class="{ on: tab === x.key }" :aria-pressed="tab === x.key" @click="tab = x.key; picked = {}">{{ x.label }} <small>{{ countOf(x.key) }}</small></button>
    </div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else>
      <div class="rfbar">
        <div class="rfsum">
          <span v-for="(f, i) in figures" :key="f.label" class="rffig" :class="{ rfbig: i === 0 }"><span :class="{ 'muted small': i }">{{ f.label }}</span><b :class="f.cls">{{ yen(f.value) }}</b><small v-if="rate > 0" class="muted">{{ rm(f.value) }}</small></span>
        </div>
        <div class="rfby"><span class="muted small">{{ t('Group by', 'まとめ方') }}</span>
          <div class="rfseg" role="group"><button v-for="g in groupings" :key="g.key" type="button" :class="{ on: by === g.key }" :aria-pressed="by === g.key" @click="setBy(g.key)">{{ g.label }}</button></div>
        </div>
      </div>
      <div v-if="pickedRows.length" class="rfbulk">
        <b>{{ t(`${pickedRows.length} ticked`, `${pickedRows.length}件選択`) }}</b>
        <label>{{ t('Submitted on', '申請日') }} <input v-model="bulkDate" type="date" :max="today()" /></label>
        <button type="button" class="btn sm" :disabled="busy || !bulkDate" @click="markSubmitted">{{ t('Mark as submitted', '申請済みにする') }}</button>
      </div>
      <div v-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
      <div v-else class="rflist" :class="'by-' + by">
        <section v-for="g in groups" :key="g.key" class="rfgrp">
          <button type="button" class="rfghead" :aria-expanded="!shut[g.key]" @click="shut[g.key] = !shut[g.key]">
            <span class="rfchev" :class="{ shut: shut[g.key] }">▾</span>
            <span class="rfgname"><span><b>{{ g.name }}</b> <span v-if="g.sub" class="small">{{ g.sub }}</span></span><small v-if="g.party" class="muted">{{ g.party }}</small></span>
            <span class="muted small rfgn">{{ t(`${g.rows.length} items`, `${g.rows.length}件`) }}</span>
            <span v-if="g.loss" class="small rfbad rfgn rfstack"><span>{{ t('loss', '損失') }} {{ yen(g.loss) }}</span><small v-if="rate > 0" class="muted">{{ rm(g.loss) }}</small></span>
            <span class="rfgsum rfstack"><b>{{ yen(g.total) }}</b><small v-if="rate > 0" class="muted">{{ rm(g.total) }}</small></span>
          </button>
          <template v-if="!shut[g.key]">
            <div class="rfr rfth">
              <span class="c-tick"></span><span class="c-car">{{ t('Car', '車両') }}</span><span class="c-type">{{ t('Tax / fee', '税・料金') }}</span><span class="c-from">{{ t('Claim from', '請求先') }}</span>
              <span class="c-amt">{{ t('Recorded', '計上額') }}</span><span class="c-claim">{{ t('Claim', '申請') }}</span><span class="c-date">{{ t('Submitted on', '申請日') }}</span><span class="c-got">{{ t('Got back', '入金額') }}</span><span class="c-loss">{{ t('Loss', '損失') }}</span>
            </div>
            <div v-for="r in g.rows" :key="r.id" class="rfr" :class="{ open: openId === r.id }" @click="toggle(r, $event)">
              <span class="c-tick"><input v-if="catOf(r) === 'not'" type="checkbox" :checked="!!picked[r.id]" :aria-label="t('Tick', '選択') + ' ' + carNo(r) + ' ' + typeOf(r)" @change="picked[r.id] = ($event.target as HTMLInputElement).checked" /></span>
              <span class="c-car"><span class="rfname"><NuxtLink :to="`/japan/${r.file_id}`" class="ac">{{ carNo(r) }}</NuxtLink> {{ refundCarName(r) }}</span><small class="muted">{{ partyOf(r.car_files) }}</small></span>
              <span class="c-type">{{ typeOf(r) }}</span>
              <span class="c-from muted">{{ fromOf(r) }}</span>
              <b class="c-amt">{{ yen(r.amount_jpy) }}</b>
              <span class="c-claim">
                <span class="rflab">{{ t('Claim', '申請') }}</span>
                <select :value="claimOf(r)" :disabled="busy || catOf(r) === 'returned' || catOf(r) === 'confirm'" :aria-label="t('Claim', '申請')" @change="setClaim(r, $event.target as HTMLSelectElement)"><option value="not">{{ t('Not submitted', '未申請') }}</option><option value="submitted">{{ t('Submitted', '申請済み') }}</option><option value="lost">{{ t('Will not return', '戻らない') }}</option></select>
              </span>
              <span class="c-date">
                <span class="rflab">{{ t('Submitted on', '申請日') }}</span>
                <input type="date" :value="r.refund_submitted || ''" :max="today()" :disabled="busy || catOf(r) === 'lost'" :aria-label="t('Submitted on', '申請日')" @change="setDate(r, ($event.target as HTMLInputElement).value)" />
                <small v-if="claimBy(r)" class="muted">{{ t('Claim by', '期限') }} {{ claimBy(r) }}</small>
              </span>
              <span class="c-got">
                <span class="rflab">{{ t('Got back', '入金額') }}</span>
                <span v-if="catOf(r) === 'lost'" class="muted">{{ yen(0) }}</span>
                <span v-else-if="catOf(r) === 'returned' || catOf(r) === 'confirm'" class="rfgot">
                  <b :class="catOf(r) === 'returned' ? 'rfok' : 'rfwarn'">{{ yen(gotOf(r)) }}</b>
                  <small class="muted">{{ catOf(r) === 'confirm' ? t('Waiting for Accounts', '経理の確認待ち') : day(r.refund_received) }}<template v-if="receiptOf(r)"> · <button type="button" class="rflink" @click="openFile(receiptOf(r).file_path)">{{ t('receipt', '領収書') }}</button></template></small>
                </span>
                <span v-else class="muted">—</span>
              </span>
              <span class="c-loss" :class="{ rfbad: lossOf(r) }">{{ lossOf(r) ? yen(lossOf(r)) : '—' }}</span>
              <span class="c-note small"><span v-if="lossOf(r)" class="rfbad">{{ t('Loss', '損失') }} {{ yen(lossOf(r)) }}</span><span v-else :class="NOTE[catOf(r)].cls">{{ t(NOTE[catOf(r)].en, NOTE[catOf(r)].ja) }}</span></span>
              <button type="button" class="c-more" :aria-expanded="openId === r.id" :aria-label="t('Claim details', '申請の詳細')">›</button>
            </div>
          </template>
        </section>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../../packages/base/app/utils/orderMoney'
import { payFileOpen } from '../../../../../../packages/base/app/utils/payFile'

const db = useDb()
const { t, item, yen, today, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const { rate, loadRate } = useRate()
const rm = (v: number) => 'RM ' + Math.round(v * rate.value).toLocaleString('en-US')
type By = 'type' | 'car' | 'from'
type Tab = RefundCat | 'all'
const rows = ref<any[]>([]), receipts = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), tab = ref<Tab>('not')
const by = ref<By>('type'), shut = ref<Record<string, boolean>>({}), openId = ref(''), picked = ref<Record<string, boolean>>({}), bulkDate = ref(today())

const byId = computed(() => new Map(receipts.value.map((x) => [x.id, x])))
const receiptOf = (r: any) => (r.refund_receipt_id ? byId.value.get(r.refund_receipt_id) || null : null)
const catOf = (r: any) => refundCat(r, receiptOf(r))
// a returned one says what came back; one waiting for Accounts shows what the receipt says
const gotOf = (r: any) => (catOf(r) === 'returned' ? Number(r.refundable_jpy) : catOf(r) === 'confirm' ? Number(receiptLine(receiptOf(r), r)?.got || 0) : 0)
const lossOf = (r: any) => { const c = catOf(r); return c === 'lost' ? Number(r.amount_jpy) : c === 'returned' || c === 'confirm' ? Math.max(0, Number(r.amount_jpy) - gotOf(r)) : 0 }
const claimOf = (r: any) => (r.refund_status === 'lost' ? 'lost' : catOf(r) === 'not' ? 'not' : 'submitted')
const NOTE: Record<RefundCat, { en: string, ja: string, cls: string }> = {
  not: { en: 'Not submitted', ja: '未申請', cls: 'muted' }, submitted: { en: 'Submitted', ja: '申請済み', cls: '' }, confirm: { en: 'To confirm', ja: '確認待ち', cls: 'rfwarn' },
  returned: { en: 'Returned', ja: '還付済み', cls: 'rfok' }, lost: { en: 'Will not return', ja: '戻らない', cls: 'muted' } }

const real = computed(() => rows.value.filter(refundShown))
const tabs = computed<{ key: Tab, label: string }[]>(() => [{ key: 'not', label: t('Not submitted', '未申請') }, { key: 'submitted', label: t('Submitted', '申請済み') }, { key: 'confirm', label: t('To confirm', '確認待ち') },
  { key: 'returned', label: t('Returned', '還付済み') }, { key: 'lost', label: t('Will not return', '戻らない') }, { key: 'all', label: t('All', 'すべて') }])
const groupings = computed<{ key: By, label: string }[]>(() => [{ key: 'type', label: t('Tax / fee', '税・料金') }, { key: 'car', label: t('Car', '車両') }, { key: 'from', label: t('Claim from', '請求先') }])
const inTab = (r: any, k: Tab) => k === 'all' || catOf(r) === k
const countOf = (k: Tab) => real.value.filter((r) => inTab(r, k)).length

// the figures above the list are for the tab chosen: the first one is the big one
const figures = computed(() => {
  const list = real.value.filter((r) => inTab(r, tab.value))
  const sum = (f: (r: any) => number) => list.reduce((s, r) => s + f(r), 0)
  const amt = (c: RefundCat) => sum((r) => (catOf(r) === c ? Number(r.amount_jpy) : 0))
  const recorded = { label: t('Recorded', '計上額'), value: sum((r) => Number(r.amount_jpy)), cls: '' }
  const got = { label: t('Got back', '入金済'), value: sum((r) => (catOf(r) === 'returned' ? gotOf(r) : 0)), cls: 'rfok' }
  const coming = { label: t('Waiting for Accounts', '確認待ち'), value: sum((r) => (catOf(r) === 'confirm' ? gotOf(r) : 0)), cls: 'rfwarn' }
  // on All, a receipt not yet confirmed does not count as a loss yet
  const lossValue = sum((r) => (tab.value !== 'confirm' && catOf(r) === 'confirm' ? 0 : lossOf(r)))
  const loss = { label: t('Loss', '損失'), value: lossValue, cls: lossValue ? 'rfbad' : '' }
  const waiting = [{ label: t('Not submitted', '未申請'), value: amt('not'), cls: '' }, { label: t('Submitted, waiting', '申請済み・待ち'), value: amt('submitted'), cls: '' }]
  return tab.value === 'not' ? [waiting[0]!] : tab.value === 'submitted' ? [waiting[1]!] : tab.value === 'confirm' ? [coming, recorded, loss]
    : tab.value === 'returned' ? [recorded, got, loss] : tab.value === 'lost' ? [{ ...loss, label: t('Will not return', '戻らない') }] : [recorded, ...waiting, coming, got, loss]
})

const ORDER = Object.keys(REFUND_TYPES)
const typeOf = (r: any) => (REFUND_TYPES[r.item_key] ? t(REFUND_TYPES[r.item_key]![0], REFUND_TYPES[r.item_key]![1]) : item(r.item_key, r.label))
const rank = (r: any) => { const i = ORDER.indexOf(r.item_key); return i < 0 ? ORDER.length : i }
const fromOf = (r: any) => { const s = refundSource(r); return s === 'tax_office' ? t('Tax office', '税務署') : s === 'jarc' ? 'JARC' : String(r.party || '').trim() || t('Not recorded', '未記録') }
const carNo = (r: any) => String(r.car_files?.no || '')
const day = (v: unknown) => (v ? omDay(String(v).slice(0, 10)) : '')
// the recycle fee must be claimed within two years of the export deregistration
const claimBy = (r: any) => { const d = String(r.car_files?.dereg_on || ''); return r.item_key === 'recycling' && catOf(r) === 'not' && d ? day(`${Number(d.slice(0, 4)) + 2}${d.slice(4, 10)}`) : '' }
const shown = computed(() => real.value.filter((r) => inTab(r, tab.value)).sort((a, b) => carNo(a).localeCompare(carNo(b)) || rank(a) - rank(b)))
const groups = computed(() => {
  const m = new Map<string, { key: string, name: string, sub: string, party: string, sort: string, rows: any[], total: number, loss: number }>()
  for (const r of shown.value) {
    const [key, name, sub, sort, party] = by.value === 'type' ? [`t:${r.item_key || r.label}`, typeOf(r), '', `${rank(r)}${typeOf(r)}`, '']
      : by.value === 'car' ? [`c:${r.file_id}`, carNo(r), refundCarName(r), carNo(r), partyOf(r.car_files)]
        : [`f:${fromOf(r)}`, fromOf(r), '', fromOf(r), '']
    let g = m.get(key!)
    if (!g) m.set(key!, g = { key: key!, name: name!, sub: sub!, party: party!, sort: sort!, rows: [], total: 0, loss: 0 })
    g.rows.push(r); g.total += Number(r.amount_jpy); g.loss += lossOf(r)
  }
  return [...m.values()].sort((a, b) => a.sort.localeCompare(b.sort))
})
const pickedRows = computed(() => shown.value.filter((r) => picked.value[r.id] && catOf(r) === 'not'))
function setBy(k: By) { by.value = k; shut.value = {}; try { localStorage.setItem('rf-group', k) } catch { /* private window */ } }
// on a narrow screen a row opens to show the claim boxes
function toggle(r: any, e: Event) {
  if ((e.target as HTMLElement).closest('a, input, select, button:not(.c-more)')) return
  openId.value = openId.value === r.id ? '' : r.id
}

async function load() {
  const [r, x] = await Promise.all([db.from('order_costs').select(REFUND_SELECT).gt('refundable_jpy', 0).not('file_id', 'is', null).limit(5000), db.rpc('refund_receipts_list')])
  const e = r.error || x.error
  if (e) err.value = /refund_submitted|refund_receipt/.test(e.message) ? 'Run supabase/migrations/158_refund_receipts.sql in the Supabase SQL Editor first.' : e.message
  rows.value = r.data || []; receipts.value = (x.data as any[]) || []; loading.value = false
}
async function save(r: any, patch: Record<string, unknown>) {
  busy.value = true; err.value = ''
  const { error } = await db.from('order_costs').update({ ...patch, updated_at: new Date().toISOString() }).eq('id', r.id)
  busy.value = false
  if (error) { err.value = error.message; return false }
  Object.assign(r, patch)
  return true
}
async function setClaim(r: any, el: HTMLSelectElement) {
  const v = el.value, was = claimOf(r)
  if (v === 'lost' && !await askYes(t('Is it certain that this money will not come back? It will count against the car’s margin.', 'この金額が戻らないことは確定していますか?車両の利益から差し引かれます。'),
    { title: t('Will not return', '戻らない'), ok: t('Yes, count it as a cost', '費用に計上する'), cancel: t('Keep waiting', '待つ'), danger: true })) { el.value = was; return }
  const patch = v === 'lost' ? { refund_status: 'lost', refundable_jpy: Number(r.amount_jpy) } : { refund_status: 'waiting', refund_submitted: v === 'submitted' ? r.refund_submitted || today() : null }
  if (!await save(r, patch)) el.value = was
}
async function setDate(r: any, v: string) { await save(r, { refund_submitted: v || null }) }
async function markSubmitted() {
  const ids = pickedRows.value.map((r) => r.id)
  busy.value = true; err.value = ''
  const { error } = await db.from('order_costs').update({ refund_submitted: bulkDate.value, updated_at: new Date().toISOString() }).in('id', ids)
  busy.value = false
  if (error) { err.value = error.message; return }
  for (const r of rows.value) if (ids.includes(r.id)) r.refund_submitted = bulkDate.value
  picked.value = {}
}
async function openFile(path: string) { err.value = ''; try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
onMounted(() => {
  try { const k = localStorage.getItem('rf-group'); if (k === 'type' || k === 'car' || k === 'from') by.value = k } catch { /* private window */ }
  loadRate().catch(() => {}); load()
})
</script>

<style scoped>
.rfhead { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px; }
.rftab { border: 0; font: inherit; font-size: 13px; cursor: pointer; }
.rfbar { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px; margin-bottom: 12px; }
.rfsum { display: flex; flex-wrap: wrap; gap: 8px 18px; align-items: flex-start; }
.rffig { display: inline-grid; grid-template-columns: auto auto; column-gap: 6px; align-items: baseline; }
.rffig small { grid-column: 2; font-size: 12px; line-height: 1.2; }
.rfstack { display: flex; flex-direction: column; align-items: flex-end; line-height: 1.3; }
.rfstack small { font-size: 11.5px; font-weight: 400; }
.rffig b { font-size: 15px; } .rffig.rfbig b { font-size: 19px; }
.rfby { display: flex; align-items: center; gap: 8px; max-width: 100%; }
.rfseg { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
.rfseg button { background: var(--s2); border: 0; color: inherit; font: inherit; font-size: 13px; padding: 7px 12px; cursor: pointer; white-space: nowrap; }
.rfseg button + button { border-left: 1px solid var(--line); }
.rfseg button.on { background: var(--ac); color: var(--onac, #1a0b05); font-weight: 700; }
.rfbulk { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; background: var(--s1); border: 1px solid var(--ac); border-radius: 12px; padding: 8px 14px; margin-bottom: 12px; }
.rfbulk label { display: inline-flex; align-items: center; gap: 8px; font-size: 13px; }

.rflist { container-type: inline-size; display: flex; flex-direction: column; gap: 12px; }
.rfgrp { border: 1px solid var(--line); border-radius: 14px; overflow: hidden; }
.rfghead { display: flex; align-items: center; gap: 10px; width: 100%; padding: 10px 14px; background: var(--s2); border: 0; color: inherit; font: inherit; text-align: left; cursor: pointer; }
.rfchev { flex: none; transition: transform .15s; } .rfchev.shut { transform: rotate(-90deg); }
.rfgname { flex: 1; min-width: 0; display: flex; flex-direction: column; overflow-wrap: anywhere; }
.rfgname small { font-size: 12px; }
.rfgn, .rfgsum { flex: none; white-space: nowrap; }

/* wide: one row per refund */
.rfr { display: grid; grid-template-columns: 18px minmax(0, 1.7fr) minmax(0, .9fr) minmax(0, .8fr) 82px 148px 136px 102px 60px; gap: 8px; align-items: center; padding: 5px 12px; border-top: 1px solid var(--line); font-size: 13px; }
.by-type .rfr, .by-from .rfr { grid-template-columns: 18px minmax(0, 2fr) minmax(0, .9fr) 82px 148px 136px 102px 60px; }
.by-car .rfr { grid-template-columns: 18px minmax(0, 1fr) minmax(0, 1fr) 82px 148px 136px 102px 60px; }
.by-type .c-type, .by-from .c-from, .by-car .c-car { display: none; }
.rfth { font-size: 12px; color: var(--mu); padding-top: 7px; padding-bottom: 7px; }
.rfr > span { min-width: 0; }
.c-type, .c-from { overflow-wrap: anywhere; }
.c-tick input { width: 18px; height: 18px; margin: 0; accent-color: var(--ac); }
.c-car { display: flex; flex-direction: column; line-height: 1.35; overflow-wrap: anywhere; }
.c-car small, .c-date small, .rfgot small { font-size: 11.5px; }
.c-amt, .c-loss { text-align: right; white-space: nowrap; }
.c-date { display: flex; flex-direction: column; gap: 2px; }
.rfr input[type='date'], .rfr select { width: 100%; min-width: 0; padding-left: 8px !important; padding-right: 4px !important; }
.rfgot { display: flex; flex-direction: column; line-height: 1.35; }
.rflink { background: none; border: 0; padding: 0; color: var(--ac); font: inherit; cursor: pointer; }
.rflab, .c-note, .c-more { display: none; }
.rfwarn { color: var(--warn); } .rfok { color: var(--ok); } .rfbad { color: var(--bad); }

/* a small laptop: the loss shows under what came back, one of type and payer goes */
@container (min-width: 701px) and (max-width: 900px) {
  .rfr, .by-type .rfr, .by-from .rfr, .by-car .rfr { grid-template-columns: 18px minmax(0, 1fr) 74px 142px 130px 90px; grid-template-areas: 'tick car amt claim date got' 'tick car amt claim date loss'; column-gap: 6px; row-gap: 0; padding-left: 8px; padding-right: 8px; }
  .c-tick { grid-area: tick; } .c-car { grid-area: car; } .c-amt { grid-area: amt; } .c-claim { grid-area: claim; } .c-date { grid-area: date; } .c-got { grid-area: got; }
  .rfr .c-loss { grid-area: loss; text-align: left; font-size: 12px; }
  .rfr .c-from, .rfr .c-type { display: none; }
  .by-car .rfr .c-type { display: block; grid-area: car; }
  .rfr .c-loss:not(.rfbad), .rfth .c-loss { display: none; }
}

/* narrow: car and amount on the row, tap it for the claim */
@container (max-width: 700px) {
  .rfth { display: none; }
  .rfr, .by-type .rfr, .by-from .rfr, .by-car .rfr { grid-template-columns: auto auto minmax(0, 1fr) auto 14px; grid-template-areas: 'tick car car amt more' 'tick type from note more'; column-gap: 8px; row-gap: 2px; padding: 8px 12px; cursor: pointer; }
  .by-type .rfr { grid-template-areas: 'tick car car amt more' 'tick from from note more'; }
  .by-from .rfr { grid-template-areas: 'tick car car amt more' 'tick type type note more'; }
  .by-car .rfr { grid-template-areas: 'tick type type amt more' 'tick from from note more'; }
  .c-tick { grid-area: tick; align-self: start; } .c-car { grid-area: car; } .c-type { grid-area: type; } .c-from { grid-area: from; font-size: 12px; } .c-amt { grid-area: amt; }
  .rfr .c-note { display: block; grid-area: note; text-align: right; white-space: nowrap; }
  .rfr .c-more { display: block; grid-area: more; background: none; border: 0; padding: 0; color: var(--mu); font-size: 20px; cursor: pointer; transition: transform .15s; }
  .rfr.open .c-more { transform: rotate(90deg); }
  .rfr .c-claim, .rfr .c-date, .rfr .c-got, .rfr .c-loss { display: none; }
  .rfr.open .c-claim, .rfr.open .c-date, .rfr.open .c-got { display: flex; flex-direction: column; gap: 3px; margin-top: 6px; }
  .rfr.open .c-claim { grid-area: claim; } .rfr.open .c-date { grid-area: date; } .rfr.open .c-got { grid-area: got; }
  .rfr.open { grid-template-areas: 'tick car car amt more' 'tick type from note more' 'claim claim claim claim claim' 'date date date date date' 'got got got got got'; }
  .by-type .rfr.open { grid-template-areas: 'tick car car amt more' 'tick from from note more' 'claim claim claim claim claim' 'date date date date date' 'got got got got got'; }
  .by-from .rfr.open { grid-template-areas: 'tick car car amt more' 'tick type type note more' 'claim claim claim claim claim' 'date date date date date' 'got got got got got'; }
  .by-car .rfr.open { grid-template-areas: 'tick type type amt more' 'tick from from note more' 'claim claim claim claim claim' 'date date date date date' 'got got got got got'; }
  .rflab { display: block; font-size: 12px; color: var(--mu); }
}
@media (max-width: 560px) {
  .rfhead .btn { width: 100%; justify-content: center; text-align: center; }
  .rfby { width: 100%; flex-wrap: wrap; }
  .rfseg { display: flex; width: 100%; }
  .rfseg button { flex: 1; padding: 9px 4px; }
  .rfghead { padding: 10px 12px; } .rfgn { display: none; }
}
</style>
