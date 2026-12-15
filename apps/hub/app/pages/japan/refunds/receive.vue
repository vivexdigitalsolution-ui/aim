<template>
  <div class="om nw rcv">
    <BackLink to="/japan/refunds">{{ t('Refunds', '還付管理') }}</BackLink>
    <h1 style="margin-top: 8px">{{ t('Record refund received', '還付の入金を記録') }}</h1>
    <p class="sub">{{ t('Start from the money and its receipt, then tick the refunds it pays back. They count as returned once Accounts match it on Bank reconciliation.', '入金と領収書を入力し、対象の還付を選んでください。経理が銀行照合で確認すると還付済みになります。') }}</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 10px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <form v-else class="nwform" @submit.prevent="save">
      <div class="card">
        <h2><span class="step">1</span> {{ t('The money and receipt', '入金と領収書') }}</h2>
        <div class="omgrid">
          <label class="f">{{ t('Received from', '支払元') }}<select v-model="f.from" required @change="pick = {}"><option value="" disabled>{{ t('Choose who paid', '選択してください') }}</option><option v-for="s in sources" :key="s.key" :value="s.key">{{ s.label }}</option></select></label>
          <label class="f">{{ t('Date received', '入金日') }}<input v-model="f.received_on" type="date" :max="today()" required /></label>
          <label class="f">{{ t('Into our bank account', '入金先の口座') }}<select v-model="f.bank_account_id" required><option v-for="b in banks" :key="b.id" :value="b.id">{{ b.nickname }} · {{ b.account_no }}</option></select></label>
          <label class="f">{{ t('Amount on the receipt (¥)', '領収書の金額(¥)') }}<OmNum v-model="f.amount" pre="¥" required /></label>
          <label class="f omwide">{{ t('Note (optional)', 'メモ(任意)') }}<input v-model="f.note" /></label>
          <div class="f omwide"><span>{{ t('Receipt (PDF or picture)', '領収書(PDF・画像)') }}</span><FileDrop v-model="file" accept="application/pdf,image/*" clearable :aria-label="t('Receipt', '領収書')" /></div>
        </div>
      </div>

      <div class="card">
        <h2><span class="step">2</span> {{ t('What does it pay back?', '対象の還付') }}</h2>
        <p v-if="!f.from" class="muted">{{ t('Choose who paid first.', '先に支払元を選んでください。') }}</p>
        <template v-else>
          <label class="rcall"><input v-model="every" type="checkbox" /> {{ t('Show every open refund', 'すべての未還付を表示') }}</label>
          <p v-if="!lines.length" class="muted">{{ t('No open refund for this payer.', '対象の還付はありません。') }}</p>
          <div v-for="r in lines" :key="r.id" class="rcrow">
            <input type="checkbox" :checked="!!pick[r.id]" :aria-label="t('Tick', '選択') + ' ' + r.car_files?.no + ' ' + typeOf(r)" @change="tick(r, ($event.target as HTMLInputElement).checked)" />
            <span class="rcwhat"><span><b>{{ r.car_files?.no }}</b> {{ refundCarName(r) }}</span><small class="muted">{{ typeOf(r) }} · {{ state(r) }}</small></span>
            <span class="rcrec"><small class="muted">{{ t('Recorded', '計上額') }}</small><b>{{ yen(r.amount_jpy) }}</b></span>
            <span class="rcgot"><OmNum v-model="got[r.id]" pre="¥" :disabled="!pick[r.id]" :aria-label="t('Got back for', '入金額') + ' ' + r.car_files?.no + ' ' + typeOf(r)" /></span>
            <span class="rcloss" :class="{ rcbad: lossOf(r) }">{{ lossOf(r) ? t('Loss ', '損失 ') + yen(lossOf(r)) : '' }}</span>
          </div>
        </template>
      </div>

      <div class="card nwsum">
        <div class="omkv"><span>{{ t('Amount on the receipt', '領収書の金額') }}</span><b>{{ both(Number(f.amount) || 0) }}</b></div>
        <div class="omkv"><span>{{ t('Ticked refunds', '選択した還付') }}</span><b>{{ both(ticked) }}</b></div>
        <div class="omkv total"><span>{{ t('Difference', '差額') }}</span><b :class="diff ? 'bad' : 'good'">{{ yen(diff) }}</b></div>
        <div v-if="loss" class="omkv"><span>{{ t('Loss on these lines', '損失') }}</span><b class="bad">{{ both(loss) }}</b></div>
        <p class="muted small">{{ t('The difference must be ¥0 to save.', '差額が¥0の場合のみ保存できます。') }}</p>
        <div v-if="formErr" class="err" role="alert" style="margin-bottom: 8px">{{ formErr }}</div>
        <div class="omrow omactions"><button class="btn omb" :disabled="busy || !chosen.length || diff !== 0">{{ busy ? t('Saving ...', '保存中 ...') : t('Save the receipt', '領収書を保存') }}</button><NuxtLink to="/japan/refunds" class="btn ghost omb">{{ t('Cancel', 'キャンセル') }}</NuxtLink></div>
      </div>
    </form>

    <div v-if="!loading && receipts.length" class="card">
      <h2>{{ t('Receipts recorded', '登録した領収書') }}</h2>
      <div v-for="x in receipts" :key="x.id" class="rcdone">
        <span class="rcwhat"><span><b>{{ x.no }}</b> · {{ x.payer }} · {{ day(x.received_on) }}</span><small class="muted">{{ x.lines.map((l: any) => l.car + ' ' + lineName(l)).join(', ') }}</small></span>
        <b>{{ yen(x.amount) }}</b>
        <span class="small" :class="x.status === 'cleared' ? 'good' : 'warnc'">{{ x.status === 'cleared' ? t('Confirmed ', '確認済 ') + day(x.cleared_on) : t('Waiting for Accounts', '経理の確認待ち') }}</span>
        <span class="rcact"><button type="button" class="rclink" @click="openFile(x.file_path)">{{ t('View', '表示') }}</button><button v-if="x.status === 'recorded'" type="button" class="rclink rcbad" :disabled="busy" @click="voidOne(x)">{{ t('Void', '取消') }}</button></span>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { omDay } from '../../../../../../packages/base/app/utils/orderMoney'
import { payFileOpen, payFilePut } from '../../../../../../packages/base/app/utils/payFile'

const db = useDb()
const { t, item, yen, today, loadCompany } = useJp()
const { rate, loadRate } = useRate()
const both = (v: number) => yen(v) + (rate.value > 0 ? ' · RM ' + Math.round(v * rate.value).toLocaleString('en-US') : '')
const rows = ref<any[]>([]), receipts = ref<any[]>([]), banks = ref<any[]>([])
const loading = ref(true), busy = ref(false), err = ref(''), msg = ref(''), formErr = ref(''), file = ref<File | null>(null), every = ref(false)
const f = reactive<any>({ from: '', received_on: today(), bank_account_id: '', amount: '' as number | '', note: '' })
const pick = ref<Record<string, boolean>>({}), got = ref<Record<string, number | ''>>({})

// still open: not given up, and no receipt yet. One already marked returned can have its receipt attached
const open = computed(() => rows.value.filter((r) => refundShown(r) && r.refund_status !== 'lost' && !r.refund_receipt_id))
const fromKey = (r: any) => (refundSource(r) === 'auction' ? 'auction:' + (String(r.party || '').trim() || 'Not recorded') : refundSource(r))
const sources = computed(() => {
  const houses = [...new Set(open.value.filter((r) => refundSource(r) === 'auction').map(fromKey))].sort()
  return [{ key: 'tax_office', label: t('Tax office (consumption tax)', '税務署(消費税)') }, { key: 'jarc', label: t('JARC (recycle fee)', 'JARC(リサイクル預託金)') }, ...houses.map((k) => ({ key: k, label: k.slice(8) }))]
})
const payer = computed(() => (f.from === 'tax_office' ? 'Tax office' : f.from === 'jarc' ? 'JARC' : f.from.slice(8)))
const lines = computed(() => open.value.filter((r) => every.value || fromKey(r) === f.from || pick.value[r.id])
  .sort((a, b) => String(a.car_files?.no).localeCompare(String(b.car_files?.no)) || String(a.label).localeCompare(String(b.label))))
const typeOf = (r: any) => (REFUND_TYPES[r.item_key] ? t(REFUND_TYPES[r.item_key]![0], REFUND_TYPES[r.item_key]![1]) : item(r.item_key, r.label))
const lineName = (l: any) => (REFUND_TYPES[l.item_key] ? t(REFUND_TYPES[l.item_key]![0], REFUND_TYPES[l.item_key]![1]) : l.label)
const day = (v: unknown) => (v ? omDay(String(v).slice(0, 10)) : '')
const state = (r: any) => (r.refund_status === 'returned' ? t('Returned before, no receipt', '還付済み(領収書なし)') : r.refund_submitted ? t('Submitted ', '申請 ') + day(r.refund_submitted) : t('Not submitted', '未申請'))
const chosen = computed(() => open.value.filter((r) => pick.value[r.id]))
const ticked = computed(() => chosen.value.reduce((s, r) => s + (Number(got.value[r.id]) || 0), 0))
const diff = computed(() => (Number(f.amount) || 0) - ticked.value)
const lossOf = (r: any) => (pick.value[r.id] && Number(got.value[r.id]) > 0 ? Math.max(0, Number(r.amount_jpy) - Number(got.value[r.id])) : 0)
const loss = computed(() => chosen.value.reduce((s, r) => s + lossOf(r), 0))
function tick(r: any, on: boolean) {
  pick.value = { ...pick.value, [r.id]: on }
  got.value = { ...got.value, [r.id]: on ? Number(r.refund_status === 'returned' ? r.refundable_jpy : r.amount_jpy) : '' }
}

async function load() {
  const [r, x, b] = await Promise.all([db.from('order_costs').select(REFUND_SELECT).gt('refundable_jpy', 0).not('file_id', 'is', null).limit(5000), db.rpc('refund_receipts_list'), db.rpc('bank_accounts_list')])
  const e = r.error || x.error || b.error
  if (e) err.value = /refund_submitted|refund_receipt/.test(e.message) ? 'Run supabase/migrations/158_refund_receipts.sql in the Supabase SQL Editor first.' : e.message
  rows.value = r.data || []; receipts.value = (x.data as any[]) || []
  banks.value = ((b.data as any[]) || []).filter((y) => y.active)
  if (!f.bank_account_id) f.bank_account_id = banks.value.find((y) => y.is_default)?.id || banks.value[0]?.id || ''
  loading.value = false
}
async function save() {
  formErr.value = ''; msg.value = ''
  if (!file.value) { formErr.value = t('Attach the receipt.', '領収書を添付してください。'); return }
  const bad = chosen.value.find((r) => !(Number(got.value[r.id]) > 0) || Number(got.value[r.id]) > Number(r.amount_jpy))
  if (bad) { formErr.value = `${bad.car_files?.no} ${typeOf(bad)}: ` + t(`enter an amount from 1 to ${yen(bad.amount_jpy)}.`, `1〜${yen(bad.amount_jpy)}の金額を入力してください。`); return }
  busy.value = true
  try {
    const path = await payFilePut(db, file.value, file.value.name)
    const { data, error } = await db.rpc('refund_receipt_save', { p: { source: f.from.startsWith('auction:') ? 'auction' : f.from, payer: payer.value, received_on: f.received_on, bank_account_id: f.bank_account_id,
      amount: Number(f.amount), note: f.note, file_path: path, file_name: file.value.name, lines: chosen.value.map((r) => ({ cost_id: r.id, got: Number(got.value[r.id]) })) } })
    if (error) throw new Error(error.message)
    msg.value = t(`${data} saved. Accounts confirm it on Bank reconciliation.`, `${data}を保存しました。経理が銀行照合で確認します。`)
    pick.value = {}; got.value = {}; file.value = null; f.amount = ''; f.note = ''; f.from = ''
    await load()
  } catch (e: any) { formErr.value = e.message }
  busy.value = false
}
async function voidOne(x: any) {
  if (!await askYes(t(`Void receipt ${x.no}? Its refunds go back to waiting.`, `${x.no}を取り消しますか?対象の還付は未入金に戻ります。`), { ok: t('Void the receipt', '取り消す'), danger: true })) return
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc('refund_receipt_void', { p_id: x.id })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load()
}
async function openFile(path: string) { err.value = ''; try { await payFileOpen(db, path) } catch (e: any) { err.value = e.message } }
onMounted(() => { loadCompany(); loadRate().catch(() => {}); load() })
</script>

<style scoped>
.rcv { container-type: inline-size; max-width: 880px; }
.rcv > .card { margin-top: 12px; }
.nwform { display: grid; gap: 14px; margin-top: 12px; }
.nwform .card { margin: 0; }
.step { display: inline-grid; place-items: center; width: 22px; height: 22px; border-radius: 50%; background: var(--ac); color: #fff; font-size: 12px; margin-right: 8px; vertical-align: 2px; }
.bad { color: var(--bad); } .good { color: var(--ok); } .warnc { color: var(--warn); }
.rcall { display: inline-flex; align-items: center; gap: 8px; font-size: 13px; margin-bottom: 8px; cursor: pointer; }
.rcrow { display: grid; grid-template-columns: 20px minmax(0, 1fr) 96px 160px 104px; grid-template-areas: 'tick what rec got loss'; gap: 10px; align-items: center; padding: 8px 0; border-top: 1px solid var(--line); }
.rcrow > input { grid-area: tick; width: 18px; height: 18px; margin: 0; accent-color: var(--ac); }
.rcwhat { grid-area: what; display: flex; flex-direction: column; min-width: 0; overflow-wrap: anywhere; line-height: 1.35; font-size: 13px; }
.rcrec { grid-area: rec; display: flex; flex-direction: column; align-items: flex-end; font-size: 13px; }
.rcgot { grid-area: got; min-width: 0; }
.rcgot :deep(input) { width: 100%; min-width: 0; text-align: right; }
.rcloss { grid-area: loss; text-align: right; font-size: 12.5px; }
.rcbad { color: var(--bad); }
.rcdone { display: grid; grid-template-columns: minmax(0, 1fr) 96px 150px 90px; gap: 10px; align-items: center; padding: 8px 0; border-top: 1px solid var(--line); }
.rcdone > b { text-align: right; }
.rcdone .rcwhat { grid-area: auto; }
.rcact { display: flex; gap: 12px; justify-content: flex-end; }
.rclink { background: none; border: 0; padding: 6px 0; color: var(--ac); font: inherit; cursor: pointer; }
.rclink.rcbad { color: var(--bad); }
@container (max-width: 640px) {
  .rcrow { grid-template-columns: 20px minmax(0, 1fr) auto; grid-template-areas: 'tick what rec' '. got got' '. loss loss'; row-gap: 6px; }
  .rcloss { text-align: left; }
  .rcloss:empty { display: none; }
  .rcdone { grid-template-columns: minmax(0, 1fr) auto; }
  .rcact { justify-content: flex-start; }
}
</style>
