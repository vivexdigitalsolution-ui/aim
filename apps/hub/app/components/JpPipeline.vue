<template>
  <div class="card" :aria-label="t('Where this car is', '車両の進捗')">
    <div class="head">
      <h2 style="margin: 0">{{ t('Where this car is', '車両の進捗') }}</h2>
      <span v-if="file.round > 1" class="chip warn">{{ t('Round ', 'ラウンド ') }}{{ file.round }}</span>
    </div>

    <ScrollRow><ol class="pipe" :aria-label="t('Steps', 'ステップ')">
      <li v-for="(k, i) in line.steps" :key="k" :class="{ done: line.done[k], now: line.now === k, view: shown === k }" tabindex="0" :aria-current="line.now === k ? 'step' : undefined" @click="shown = k" @keydown.enter="shown = k">
        <div class="dot">{{ line.done[k] ? '✓' : i + 1 }}</div>
        <div class="lb">{{ pipe(k) }}</div>
        <div class="dt">{{ line.done[k] ? dateOf(k) : line.now === k ? t('now', '現在') : '' }}</div>
      </li>
    </ol></ScrollRow>

    <div class="nowbox" :class="{ other: shown !== line.now }">
      <div class="row wrap" style="gap: 8px; align-items: baseline">
        <b class="ttl">{{ shown === line.now ? t('Now: ', '現在: ') : line.done[shown] ? t('Done: ', '完了: ') : t('Later: ', '今後: ') }}{{ pipe(shown) }}</b>
        <span class="muted small">{{ blurb(shown) }}</span>
      </div>
      <div class="check">
        <label v-for="x in tasks" :key="x.key" :class="{ on: isOn(x.key) }"><input type="checkbox" :checked="isOn(x.key)" :disabled="busy || ended || locked" @change="emit('tick', shown + '.' + x.key, ($event.target as HTMLInputElement).checked)" /> {{ t(x.en, x.ja) }}</label>
      </div>
      <NuxtLink v-if="shown === 'port' && isStaff && file.result === 'won'" :to="'/japan/port/' + file.id" class="gobtn" :class="{ ghost: line.done.port }">
        <span>{{ line.done.port ? t('Go to At port page', '港ページへ') : t('Go to At port page to complete this step', '港ページへ移動してこの工程を完了') }}</span><svg class="gochev" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9.500 5 7 7-7 7" /></svg>
      </NuxtLink>
      <div v-if="shown === 'invoice' && isStaff && file.result === 'won'" class="invbox">
        <template v-if="inv">
          <div class="invline"><span>{{ t('Invoice', '請求書') }} <b>{{ inv.invoice_no || inv.no }}</b></span><span class="chip" :class="inv.issued ? 'ok' : 'warn'">{{ inv.issued ? t('issued', '発行済み') : t('draft', '下書き') }}</span><b>{{ yen(inv.total) }}</b></div>
          <NuxtLink :to="'/money/' + inv.id" class="gobtn" :class="{ ghost: inv.issued }">
            <span>{{ inv.issued ? t('Go to Invoice page', '請求書ページへ') : t('Go to Invoice page to complete this step', '請求書ページへ移動してこの工程を完了') }}</span><svg class="gochev" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9.500 5 7 7-7 7" /></svg>
          </NuxtLink>
        </template>
        <template v-else>
          <p class="small muted" style="margin: 0 0 10px">{{ t('The car, buyer, price, CIF and inland are filled in from this car file. Choose the payment term here; the invoice date and the due dates are checked on the next screen.', '車両・請求先・価格・CIF・陸送費は車両ファイルから自動入力されます。ここで支払条件を選び、請求日と期日は次の画面で確認します。') }}</p>
          <div class="invgrid">
            <label class="f">{{ t('Payment term', '支払条件') }}
              <select v-model="invKey"><option v-if="!invKey" value="" disabled>{{ t('Choose a term', '条件を選択') }}</option><option v-for="o in invOptions" :key="o.key" :value="o.key">{{ o.label }}</option></select>
            </label>
            <label class="f">{{ invPct >= 100 ? t('Payment due, days after the invoice', '支払期限(請求日から日数)') : t('Deposit due, days after the invoice', '手付金期限(請求日から日数)') }}<NumInput v-model="invDep" /></label>
            <label v-if="invPct < 100" class="f">{{ t('Balance due, days before the ETA', '残金期限(ETAの何日前)') }}<NumInput v-model="invBal" /></label>
            <label v-if="'bill_company' in file" class="f" style="grid-column: 1 / -1">{{ t('Bill to', '請求先') }}
              <select v-model="invBill"><option :value="null">{{ invCompanies.length ? t('The dealer’s default company', 'ディーラーの既定の会社') : t('The dealer has no company set up', 'ディーラーに会社が登録されていません') }}</option><option v-for="c in invCompanies" :key="c.id" :value="c.id">{{ c.name }}</option></select>
              <span class="muted small">{{ t('The company the invoice is made out to. It can still be changed on the invoice.', '請求書の宛名になる会社。請求書でも変更できます。') }}</span></label>
            <label v-if="'deposit_jpy' in file" class="f">{{ t('Deposit asked (¥)', '手付金額 (¥)') }}<NumInput v-model="invDeposit" /><span class="muted small">{{ t('Leave empty when the dealer pays the full amount.', '全額払いの場合は空欄のままにしてください。') }}</span></label>
          </div>
          <div class="row wrap act"><button type="button" class="btn" :disabled="invBusy || busy" @click="makeInvoice">{{ t('Create the invoice', '請求書を作成') }}</button></div>
        </template>
        <div v-if="invErr" class="err" role="alert" style="margin-top: 8px">{{ invErr }}</div>
      </div>
      <div v-if="!ended" class="row wrap act">
        <template v-if="mark.kind === 'auto'"><span class="small muted">{{ autoHint(shown) }}</span></template>
        <template v-else>
          <button v-if="!line.done[shown] && !locked" type="button" class="btn pri" :disabled="busy" @click="emit('mark', shown, true)">{{ t('Mark “' + pipe(shown) + '” done', '「' + pipe(shown) + '」を完了にする') }}</button>
          <button v-else-if="line.done[shown] && isAdmin" type="button" class="btn ghost sm" :disabled="busy" @click="emit('mark', shown, false)">{{ t('Undo this step', 'この完了を取り消す') }}</button>
          <span v-if="mark.kind === 'stage' && !locked" class="small muted">{{ t('The dealer is told when this step is marked.', 'このステップを完了にするとディーラーに通知されます。') }}</span>
        </template>
        <span v-if="shown === 'port' && !line.done.port && portSt && !portSt.ok" class="small bad">{{ t('Not ready: ', '未完了: ') }}{{ portMissing }}</span>
        <button v-if="isAdmin && shown !== line.now && line.now" type="button" class="btn ghost sm" @click="shown = line.now">{{ t('Back to the current step', '現在のステップへ') }}</button>
      </div>
    </div>

    <div v-if="warns.length" class="warns">
      <div v-for="w in warns" :key="w.text" class="warnline" :class="{ soft: w.soft }" role="alert">{{ w.text }}</div>
    </div>

    <div v-if="problems.length" class="hist">
      <div class="small muted" style="margin-bottom: 4px">{{ t('History of problems', '問題の履歴') }}</div>
      <div v-for="p in problems" :key="p.id" class="small hi">{{ t('Round ', 'ラウンド ') }}{{ p.round }}: {{ why(p.reason) }} → {{ out(p.outcome) }}<template v-if="p.deposit_action !== 'none'"> · {{ t('deposit ', '手付金 ') }}{{ dep(p) }}</template><template v-if="p.note"> · {{ p.note }}</template></div>
    </div>

    <div v-if="file.result === 'won' && !file.closed_at" class="prob-wrap">
      <button type="button" class="btn ghost sm" @click="open = !open">⚠ {{ t('Problem / return to Japan', '問題あり・日本へ返送') }}</button>
      <div v-if="open" class="prob">
        <h3>{{ t('Problem with this car', 'この車両の問題') }}</h3>
        <label class="f">{{ t('What happened?', '何がありましたか?') }}
          <select v-model="form.reason"><option value="no_payment">{{ t('The buyer did not pay the balance', '買い手が残金を支払わない') }}</option><option value="car_issue">{{ t('Problem with the car (damage, papers)', '車両の問題(損傷・書類)') }}</option><option value="cancelled">{{ t('The buyer cancelled', '買い手がキャンセル') }}</option><option value="other">{{ t('Other', 'その他') }}</option></select>
        </label>
        <div class="small muted">{{ t('Choose what happens next. The old round stays in the history with its costs and invoice, and a new round starts from the step shown.', '次の対応を選びます。以前のラウンドは費用・請求とともに履歴に残り、新しいラウンドが指定のステップから始まります。') }}</div>
        <div class="opts">
          <label v-for="o in OUTCOMES" :key="o.key" class="opt" :class="{ on: form.outcome === o.key, off: o.key === 'other' || o.key === 'auction' ? !!file.bid_id : false }">
            <input v-model="form.outcome" type="radio" :value="o.key" :disabled="(o.key === 'other' || o.key === 'auction') && !!file.bid_id" />
            <b>{{ t(o.en, o.ja) }}</b><span>{{ t(o.den, o.dja) }}</span>
          </label>
        </div>
        <p v-if="file.bid_id" class="small muted">{{ t('This car came from a bid, so it can only be shipped again to the same dealer, or closed.', 'この車両は入札由来のため、同じディーラーへ再出荷するか、完了にするかのみ選べます。') }}</p>
        <label class="f">{{ t('The buyer’s deposit', '買い手の手付金') }}
          <select v-model="form.deposit"><option value="none">{{ t('Nothing to decide (no deposit)', '判断不要(手付金なし)') }}</option><option value="refund">{{ t('Refund it in full', '全額返金') }}</option><option value="refund_partly">{{ t('Refund part, after our costs and loss', '費用・損失を引いて一部返金') }}</option><option value="keep">{{ t('Keep it all (burn)', '全額没収') }}</option></select>
        </label>
        <label v-if="form.deposit === 'refund_partly'" class="f">{{ t('Amount to refund (¥)', '返金額 (¥)') }}<NumInput v-model="form.refund" /></label>
        <label class="f">{{ t('Note (staff only)', 'メモ(社内のみ)') }}<input v-model="form.note" /></label>
        <p class="small muted">{{ t('The refund or the kept deposit is only recorded here and in the invoice history. Pay a refund from the invoice screen. Return costs (freight back, port, storage) are normal costs on this car.', '返金・没収は記録のみです。返金の支払は請求画面で行ってください。返送費用(運賃・港・保管)は通常の費用として登録します。') }}</p>
        <div v-if="err" class="err">{{ err }}</div>
        <div class="row wrap act"><button type="button" class="btn pri" :disabled="busy || !form.outcome" @click="submit">{{ t('Record the problem', '問題を記録') }}</button><button type="button" class="btn ghost" @click="open = false">{{ t('Cancel', '取消') }}</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { OM_DEFAULT_DAYS, omTermOptions } from '../../../../packages/base/app/utils/orderMoney'
import { pipelineOf, PAGE_STEPS, STEP_MARK, STEP_TASKS, type PipelineStep } from '@aim/core'

const props = defineProps<{ file: any; stages: any[]; inside: any[]; ticks: Set<string>; money: any; ship: any; problems: any[]; busy?: boolean }>()
const emit = defineEmits<{ mark: [step: PipelineStep, on: boolean]; tick: [task: string, on: boolean]; changed: [] }>()
const db = useDb()
const { isStaff, isAdmin } = useAuth()
const { t, pipe, yen, today: todayFn } = useJp()
const today = todayFn()

// the invoice of this car: made from the car file (everything filled in), then issued on its own screen with the term chosen here
const inv = ref<any>(null), invBusy = ref(false), invErr = ref('')
const invTerms = ref<any[]>([]), invKey = ref(''), invDep = ref<number | null>(OM_DEFAULT_DAYS.dep), invBal = ref<number | null>(OM_DEFAULT_DAYS.bal)
const invOptions = computed(() => omTermOptions(invTerms.value, OM_DEFAULT_DAYS.dep, OM_DEFAULT_DAYS.bal))
const invChosen = computed(() => invOptions.value.find((o) => o.key === invKey.value) || null)
const invPct = computed(() => invChosen.value?.pct ?? 0)
watch(invKey, () => { if (invChosen.value) { invDep.value = invChosen.value.dep; invBal.value = invChosen.value.bal } })
const invBill = ref<string | null>(null), invDeposit = ref<number | null>(null), invCompanies = ref<{ id: string; name: string }[]>([])
async function loadInv() {
  const r = await db.rpc('car_file_invoice', { p_file: props.file.id }); inv.value = r.error ? null : r.data || null
  if (inv.value || !isStaff.value) return
  if (props.file.ap_id) {      // the dealer's saved terms (before database file 122 there are none: the standard ones show)
    const q = await db.from('dealer_pay_terms').select('*').eq('ap_id', props.file.ap_id).order('is_main', { ascending: false }).order('deposit_pct')
    invTerms.value = q.error ? [] : q.data || []
  }
  if (!invKey.value) invKey.value = invTerms.value.find((x) => x.is_main)?.id || ''
  invBill.value = props.file.bill_company || null; invDeposit.value = props.file.deposit_jpy == null ? null : Number(props.file.deposit_jpy)
  if (props.file.dealer_id) { const c = await db.from('dealer_companies').select('id,name').eq('dealer_id', props.file.dealer_id).eq('active', true).order('name'); invCompanies.value = (c.data as any[]) || [] }
}
async function makeInvoice() {
  invErr.value = ''
  const hand = !props.file.bid_id && !props.file.ap_id
  if (!invChosen.value && (hand || invTerms.value.length)) { invErr.value = t('Choose the payment term', '支払条件を選択してください'); return }
  const dep = Number(invDep.value), bal = Number(invBal.value)
  if (invChosen.value && (!(dep >= 0 && dep <= 90) || (invPct.value < 100 && !(bal >= 0 && bal <= 90)))) { invErr.value = t('Days are between 0 and 90', '日数は0〜90で入力してください'); return }
  invBusy.value = true
  const own: Record<string, unknown> = {}      // the bill-to company and the deposit are chosen here, on the car file the invoice is made from
  if ('bill_company' in props.file) own.bill_company = invBill.value || null
  if ('deposit_jpy' in props.file) own.deposit_jpy = invDeposit.value == null ? null : Number(invDeposit.value)
  if (Object.keys(own).length) { const u = await db.from('car_files').update(own).eq('id', props.file.id); if (u.error) { invBusy.value = false; invErr.value = u.error.message; return } }
  const { data, error } = await db.rpc('money_order_from_file', { p_file: props.file.id, p_deposit_pct: hand ? invPct.value : null })
  invBusy.value = false
  if (error) { invErr.value = error.message; return }
  // the choices travel in the address; the invoice screen fills its term and days from them
  await navigateTo({ path: '/money/' + data, query: invChosen.value ? { term: invChosen.value.key, dep: String(dep), bal: String(invPct.value >= 100 ? 0 : bal) } : {} })
}
watch(() => [props.file.id, props.money], loadInv)
onMounted(loadInv)

const line = computed(() => pipelineOf(props.file, props.stages.map((s) => s.stage), props.inside.map((p) => p.step)))
const ended = computed(() => !!props.file.closed_at || props.file.result === 'lost' || props.file.result === 'cancelled')
const shown = ref<PipelineStep>('order')
watch(() => line.value.now, (n) => { shown.value = n || line.value.steps[line.value.steps.length - 1]! }, { immediate: true })
const mark = computed(() => STEP_MARK[shown.value])
const tasks = computed(() => STEP_TASKS[shown.value])
// a done step counts all its tasks as done
const portSt = ref<any>(null)
async function loadPort() { if (shown.value !== 'port' || !isStaff.value) return; const r = await db.rpc('port_status', { p_file: props.file.id }); portSt.value = r.error ? null : r.data }
watch(() => [shown.value, props.file.id, props.stages.length], loadPort)
onMounted(loadPort)
const locked = computed(() => PAGE_STEPS.includes(shown.value))       // completed on its own page: the checks here are only shown
const isOn = (k: string) => line.value.done[shown.value] || (shown.value === 'port' && portSt.value ? !!portSt.value[k] : props.ticks.has(shown.value + '.' + k))
const portMissing = computed(() => {
  const s = portSt.value; if (!s) return ''
  const m: string[] = []
  if (!s.photos) m.push(t('port photos', '港の写真')); if (!s.engine) m.push(t('engine number and photo', 'エンジン番号と写真')); if (!s.spares) m.push(t('spare parts', '付属品'))
  if (!s.plate_known) m.push(t('number plate / shaken (have or not)', 'ナンバー・車検の有無')); else if (!s.dereg) m.push(t('deregistration', '抹消登録'))
  if (!s.vessel) m.push(t('vessel booked', 'ブッキング')); if (!s.docs) m.push(t('car documents', '車両書類'))
  return m.join(', ')
})


function dateOf(k: PipelineStep) {
  const m = STEP_MARK[k]
  const d = m.kind === 'stage' ? props.stages.filter((s) => s.stage === m.stage).at(-1)?.created_at : m.kind === 'inside' ? props.inside.find((p) => p.step === k)?.done_at : k === 'closed' ? props.file.closed_at : null
  return d ? new Date(d).toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }) : ''
}
const BLURB: Record<PipelineStep, [string, string]> = {
  order: ['The order was taken', '受注済み'], bidding: ['Bidding or buying at the auction', 'オークションで入札・購入'], won: ['Won: inspection and transfer to the port', '落札:検査と港への搬送'],
  sold: ['PAW-J stock sold to a buyer', 'PAW-J在庫を買い手に販売'], invoice: ['Make and issue the invoice here. Nothing is sent automatically: send it to the dealer yourself.', 'ここで請求書を作成・発行します。自動送信はされません。ディーラーへは別途お送りください。'], deposit: ['The dealer’s deposit is in our bank', '手付金の入金'],
  port: ['The car is at the port: photos, engine number, spare parts, deregistration, vessel booking and car documents', '港:写真・エンジン番号・付属品・抹消登録・船のブッキング・車両書類'],
  shipped: ['The ship has sailed', '出港済み'], bl: ['The bill of lading is received from the shipping company', '船会社からB/Lを受領'], soft: ['The soft copy of the documents is sent to the dealer', '書類のコピーをディーラーへ送付'], balance: ['The balance is fully in our bank (due 7 days before ETA)', '残金の全額入金(ETAの7日前が期限)'],
  originals: ['The original documents are couriered to the dealer', '原本をディーラーへ発送'], arrived: ['The car has arrived at the destination port', '仕向港に到着'], closed: ['The case is finished', '案件完了'],
}
const blurb = (k: PipelineStep) => t(BLURB[k][0], BLURB[k][1])
function autoHint(k: PipelineStep) {
  const h: Partial<Record<PipelineStep, [string, string]>> = {
    order: ['Done when the order is entered.', '受注登録で完了します。'], bidding: ['Done when the auction result is entered (Deal card).', '落札結果の入力で完了します(取引条件)。'], won: ['Done when you press “Mark won” in the Deal card.', '「落札にする」を押すと完了します。'],
    sold: ['Done when you enter the dealer and their price in Car and order.', '「車両・受注内容」でディーラーと価格を入力すると完了します。'], closed: ['Done when you press “Close the case”.', '「案件を完了する」で完了します。'],
  }
  return h[k] ? t(h[k]![0], h[k]![1]) : ''
}

// ── warnings about the balance ──
const days = (a: string, b: string) => Math.round((Date.parse(a) - Date.parse(b)) / 86_400_000)
const warns = computed(() => {
  const out: { text: string; soft?: boolean }[] = []
  const m = props.money, d = line.value.done
  if (!m?.issued || d.balance || ended.value) return out
  const due: string | null = m.balance_due || null, left = Number(m.outstanding) > 0
  const eta: string | null = props.ship?.eta ? String(props.ship.eta).slice(0, 10) : null
  if (left && eta && eta <= today) out.push({ text: t('The car has arrived (ETA ' + eta + ') and the balance is still not paid. Do not release the original documents.', '車両は到着済み(ETA ' + eta + ')ですが、残金が未入金です。原本は渡さないでください。') })
  if (left && due && due < today) out.push({ text: t('The balance due date (' + due + ') has passed: ' + days(today, due) + ' day(s) late. It is not fully in our bank.', '残金の期限(' + due + ')を' + days(today, due) + '日過ぎています。全額の入金が確認できていません。') })
  else if (left && due && d.shipped) out.push({ soft: true, text: t('The balance falls due on ' + due + ' (7 days before ETA).', '残金の期限は ' + due + ' です(ETAの7日前)。') })
  return out
})

// ── a car that comes back ──
const OUTCOMES = [
  { key: 'same', en: 'Ship again to the same buyer', ja: '同じ買い手へ再出荷', den: 'Start again at “Shipment booked”. Put the extra charges (freight back, storage, re-shipping) on the buyer’s invoice.', dja: '「船積み手配」からやり直し。追加費用(返送運賃・保管・再出荷)は買い手の請求に加えます。' },
  { key: 'other', en: 'Sell to another buyer', ja: '別の買い手へ販売', den: 'The car becomes PAW-J stock at “Sold to buyer”. The first buyer’s invoice is kept as a record.', dja: '「販売済み」からのPAW-J在庫になります。最初の買い手の請求は記録として残ります。' },
  { key: 'auction', en: 'Put back to auction', ja: 'オークションへ再出品', den: 'Start again at “Bidding” as a new round with a new lot.', dja: '新しいラウンドとして「入札」からやり直し。' },
  { key: 'close', en: 'Close as a loss', ja: '損失として完了', den: 'Close the case. The costs stay recorded.', dja: '案件を完了にします。費用は記録に残ります。' },
]
const open = ref(false), err = ref('')
const form = reactive<{ reason: string; outcome: string; deposit: string; refund: number | null; note: string }>({ reason: 'no_payment', outcome: '', deposit: 'none', refund: null, note: '' })
const WHY: Record<string, [string, string]> = { no_payment: ['buyer did not pay', '買い手が未払い'], car_issue: ['problem with the car', '車両の問題'], cancelled: ['buyer cancelled', '買い手キャンセル'], other: ['other', 'その他'] }
const why = (k: string) => t(WHY[k]?.[0] || k, WHY[k]?.[1] || k)
const out = (k: string) => { const o = OUTCOMES.find((x) => x.key === k); return o ? t(o.en, o.ja) : k }
const dep = (p: any) => p.deposit_action === 'keep' ? t('kept', '没収') : p.deposit_action === 'refund' ? t('refunded in full', '全額返金') : t('part refunded ¥', '一部返金 ¥') + Number(p.deposit_refund_jpy).toLocaleString('en-US')
async function submit() {
  err.value = ''
  if (form.deposit === 'refund_partly' && form.refund == null) { err.value = t('Enter the amount to refund', '返金額を入力してください'); return }
  if (!await askYes(t('Record this problem and start a new round? The old round stays in the history.', 'この問題を記録して新しいラウンドを始めますか?以前のラウンドは履歴に残ります。'), { title: t('Problem / return', '問題・返送'), ok: t('Record it', '記録する'), cancel: t('Go back', '戻る'), danger: form.outcome === 'close' })) return
  const r = await db.rpc('jp_problem', { p_file: props.file.id, p_reason: form.reason, p_outcome: form.outcome, p_note: form.note || null, p_deposit: form.deposit, p_refund: form.deposit === 'refund_partly' ? form.refund : null })
  if (r.error) { err.value = r.error.message; return }
  open.value = false; Object.assign(form, { outcome: '', deposit: 'none', refund: null, note: '' })
  emit('changed')
}
</script>

<style scoped>
.head { display: flex; gap: 10px; align-items: center; margin-bottom: 10px; }
.pipe { list-style: none; margin: 0; padding: 14px 14px 0; display: flex; }
.pipe li { flex: 1 0 84px; min-width: 84px; position: relative; text-align: center; padding: 0 3px 6px; cursor: pointer; outline: none; }
.pipe li::before { content: ""; position: absolute; top: 13px; left: -50%; width: 100%; height: 3px; background: var(--line); z-index: 0; transition: background .4s; }
.pipe li:first-child::before { display: none; }
.pipe li.done::before { background: var(--ac); }
.pipe li.now::before { background: var(--ac); }
.dot { position: relative; z-index: 1; width: 28px; height: 28px; border-radius: 50%; margin: 0 auto 6px; display: grid; place-items: center; background: var(--s2); border: 2px solid var(--line); font-size: 13px; color: var(--mu); transition: all .3s; }
.pipe li:hover .dot, .pipe li:focus-visible .dot { border-color: var(--ac); color: var(--ac); transform: scale(1.12); }
.pipe li.view .dot { border-color: var(--ac); }
.pipe li.done .dot { background: var(--ac); border-color: var(--ac); color: #1a0b05; font-weight: 700; }
.pipe li.now .dot { background: var(--ac); border-color: var(--ac); color: #fff; animation: blink 1.3s ease-in-out infinite; }
@keyframes blink { 0% { box-shadow: 0 0 0 0 rgba(255, 107, 53, .7); } 70%, 100% { box-shadow: 0 0 0 10px rgba(255, 107, 53, 0); } }
@media (prefers-reduced-motion: reduce) { .pipe li.now .dot { animation: none; box-shadow: 0 0 0 4px rgba(255, 107, 53, .35); } }
.lb { font-size: 12px; line-height: 1.25; color: var(--mu); } .pipe li.done .lb { color: var(--tx); } .pipe li.now .lb { color: var(--ac); font-weight: 700; }
.dt { font-size: 11px; color: var(--mu); margin-top: 2px; min-height: 14px; }
.nowbox { margin-top: 12px; border: 1px solid #6a3a22; background: #221610; border-radius: 12px; padding: 12px 14px; display: grid; gap: 10px; }
.nowbox.other { border-color: var(--line); background: var(--s2); }
.nowbox .ttl { color: var(--ac); } .nowbox.other .ttl { color: var(--tx); }
.check { display: flex; flex-wrap: wrap; gap: 8px; }
.check label { display: flex; gap: 6px; align-items: center; background: var(--s2); border: 1px solid var(--line); border-radius: 99px; padding: 5px 12px; cursor: pointer; transition: all .2s; font-size: 13px; }
.nowbox.other .check label { background: var(--s1); }
.check label:hover { border-color: var(--ac); } .check label.on { border-color: var(--ac); color: var(--ac); }
.check input { accent-color: var(--ac); width: auto; height: auto; }
.invbox { margin-top: 12px; padding: 12px 14px; border: 1px solid var(--line); border-radius: 12px; background: var(--s1, rgba(255, 255, 255, .03)); }
.invline { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 12px; margin-bottom: 10px; } .invline b:last-child { margin-left: auto; }
.invgrid { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; align-items: start; } .invgrid .f { margin: 0; }
.invbox .act { margin-top: 12px; }
.act { gap: 8px; justify-content: flex-start; align-items: center; }
.btn:not(:disabled):hover { background: var(--ac); border-color: var(--ac); color: #fff; transform: translateY(-1px); box-shadow: 0 4px 14px rgba(255, 107, 53, .28); }
.btn { transition: all .18s; } .btn.pri { background: var(--ac); border-color: var(--ac); color: #fff; }
.warns { display: grid; gap: 8px; margin-top: 10px; }
.warnline { border: 1px solid #6b2a31; background: #2a1316; color: #ffb4bb; border-radius: 10px; padding: 8px 12px; font-size: 13px; }
.warnline.soft { border-color: #5a4520; background: #271f10; color: #ffd88a; }
.hist { margin-top: 10px; } .hi { padding: 3px 0; }
.bad { color: var(--bad); }
/* the same look as the Back link: accent text, no box, a chevron */
.gobtn { display: inline-flex; align-items: center; gap: 2px; align-self: flex-start; width: fit-content; max-width: 100%; font-size: 14px; font-weight: 600; padding: 4px 2px 4px 8px; margin-left: -8px; border-radius: 8px; color: var(--ac); text-decoration: none; transition: background .18s; }
.gobtn:hover { background: var(--acbg, rgba(255, 255, 255, .06)); }
.gochev { width: 22px; height: 22px; flex: none; }
.prob-wrap { margin-top: 12px; }
.prob { border: 1px solid #6b2a31; background: #1f1214; border-radius: 12px; padding: 14px; margin-top: 10px; display: grid; gap: 10px; }
.prob h3 { margin: 0; font-size: 14px; color: #ff8a95; }
.opts { display: grid; grid-template-columns: repeat(2, 1fr); gap: 8px; }
.opt { display: grid; gap: 2px; text-align: left; background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; cursor: pointer; transition: all .18s; position: relative; }
.opt:hover:not(.off) { border-color: var(--ac); background: #2a1a12; transform: translateY(-1px); }
.opt.on { border-color: var(--ac); background: #2a1a12; } .opt.off { opacity: .45; cursor: not-allowed; }
.opt input { position: absolute; opacity: 0; } .opt b { color: var(--ac); } .opt span { font-size: 12px; color: var(--mu); }
@media (max-width: 760px) {
  .pipe { flex-direction: column; overflow: visible; }
  .pipe li { flex: none; display: flex; align-items: center; gap: 12px; text-align: left; padding: 6px 0; min-width: 0; }
  .pipe li::before { top: -14px; left: 13px; width: 3px; height: 100%; }
  .dot { margin: 0; flex: none; } .lb { flex: 1; } .dt { margin: 0; min-height: 0; }
  .opts { grid-template-columns: 1fr; }
}
</style>
