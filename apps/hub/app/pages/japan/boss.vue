<template>
  <div>
    <JpNav />
    <h1>{{ t('Boss view', '経営ビュー') }}</h1>
    <p class="sub">{{ t('Margin and commission for the cars won in one month. Yen, with RM at today’s rate.', '月ごとの落札車両の利益とコミッションです。円と本日レートのRM換算で表示します。') }}</p>
    <div class="row wrap" style="gap: 10px; justify-content: flex-start; margin-bottom: 14px">
      <label class="f" style="margin: 0">{{ t('Month', '対象月') }}<input v-model="month" type="month" @change="load" /></label>
    </div>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else-if="data">
      <div class="tiles">
        <div class="card tile" :aria-label="t('Cars won', '落札台数')"><span class="muted small">{{ t('Cars won', '落札台数') }}</span><b>{{ cars.length }}</b></div>
        <div class="card tile" :aria-label="t('Final margin', '最終利益')"><span class="muted small">{{ t('Final margin', '最終利益') }}</span><b :class="sum.final >= 0 ? 'up' : 'down'">{{ yen(sum.final) }}</b><span class="muted small">{{ inRm(sum.final) }}</span></div>
        <div class="card tile" :aria-label="t('Commission payable', '支払コミッション')"><span class="muted small">{{ t('Sales commission', '営業コミッション') }}</span><b>{{ yen(sum.commission) }}</b><span class="muted small">{{ inRm(sum.commission) }}</span></div>
        <div class="card tile" :aria-label="t('Refunds still waiting', '還付待ち')"><span class="muted small">{{ t('Refunds still waiting (all months)', '還付待ち(全期間)') }}</span><b>{{ yen(data.refunds_waiting) }}</b><span class="muted small">{{ inRm(Number(data.refunds_waiting)) }}</span></div>
      </div>
      <p v-if="sum.open" class="small" style="color: var(--warn)">{{ t(`${sum.open} car(s) have no commission worked out yet: the totals count them without it.`, `コミッション未計算の車両が${sum.open}台あります。合計はコミッションを含めずに集計しています。`) }}</p>
      <p v-if="sum.noMargin" class="small" style="color: var(--warn)">{{ t(`${sum.noMargin} car(s) have no CIF set, so their margin is unknown and left out.`, `CIF未設定のため利益を計算できない車両が${sum.noMargin}台あります(合計に含みません)。`) }}</p>
      <p v-if="sum.rolesRm" class="small muted">{{ t('Commission by role from Sales orders on these cars, in RM, not deducted above: ', 'これらの車両の役割別コミッション(Sales orders、RM。上記には含みません): ') }}<b>{{ rm(sum.rolesRm) }}</b></p>

      <div class="card" style="margin-top: 14px" :aria-label="t('Waiting for approval', '承認待ち')">
        <h2>{{ t('Waiting for your approval', '承認待ち') }}</h2>
        <div v-if="!waiting.length" class="muted small" style="margin-top: 8px">{{ t('Nothing here.', '該当なし') }}</div>
        <div v-for="c in waiting" :key="c.file.id" class="line">
          <div style="min-width: 0">
            <NuxtLink :to="`/japan/${c.file.id}`" class="ac">{{ c.file.no }}</NuxtLink> <b>{{ car(c.file) }}</b>
            <div class="small muted">{{ c.salesperson }} · {{ t('margin before commission', '控除前利益') }} {{ yen(c.res.marginJpy) }}<template v-if="c.res.estimates"> · {{ t(`${c.res.estimates} cost(s) still estimates`, `概算の費用${c.res.estimates}件`) }}</template></div>
          </div>
          <div class="right"><b>{{ yen(c.commission.total) }}</b><button class="btn sm" :disabled="busy" @click="approve(c)">{{ t('Approve', '承認') }}</button></div>
        </div>
      </div>

      <div class="card" style="margin-top: 14px" :aria-label="t('Approved, to be paid', '承認済み・未払い')">
        <h2>{{ t('Approved, to be paid (all months)', '承認済み・未払い(全期間)') }}</h2>
        <div v-if="!data.unpaid.length" class="muted small" style="margin-top: 8px">{{ t('Nothing here.', '該当なし') }}</div>
        <div v-for="u in data.unpaid" :key="u.file_id" class="line">
          <div style="min-width: 0">
            <NuxtLink :to="`/japan/${u.file_id}`" class="ac">{{ u.no }}</NuxtLink> <b>{{ u.car }}</b>
            <div class="small muted">{{ u.salesperson }}</div>
            <div v-if="u.result !== 'won'" class="small" style="color: var(--bad)">{{ t('This car is no longer marked won. Take the approval back.', 'この車両は落札でなくなりました。承認を取り消してください。') }}</div>
          </div>
          <div class="right"><b>{{ yen(u.amount_jpy) }}</b>
            <button class="btn sm" :disabled="busy || u.result !== 'won'" @click="openPay(u)">{{ t('Record payment', '支払を記録') }}</button>
            <button class="btn ghost sm" :disabled="busy" @click="withdraw(u)">{{ t('Take back', '承認取消') }}</button>
          </div>
        </div>
      </div>

      <div class="card" style="margin-top: 14px" :aria-label="t('Cars of the month', '当月の車両')">
        <h2>{{ t('Cars of the month', '当月の車両') }}</h2>
        <div v-if="!cars.length" class="muted small" style="margin-top: 8px">{{ t('No car won in this month.', 'この月の落札車両はありません。') }}</div>
        <div v-for="c in cars" :key="c.file.id" class="line">
          <div style="min-width: 0">
            <NuxtLink :to="`/japan/${c.file.id}`" class="ac">{{ c.file.no }}</NuxtLink> <b>{{ car(c.file) }}</b>
            <div class="small muted">{{ [c.file.party_name, c.salesperson].filter(Boolean).join(' · ') }}</div>
            <div class="small muted">{{ c.res.fromInvoice ? t('invoice', '請求') : t('expected', '見込み') }} {{ yen(c.res.receivedJpy) }} · {{ t('cost', '費用') }} {{ yen(c.res.costJpy) }}<template v-if="c.com != null"> · {{ t('commission', 'コミッション') }} {{ yen(c.com) }}<template v-if="c.approval?.paid_on"> {{ t('(paid)', '(支払済)') }}</template></template></div>
            <div v-if="c.com == null && c.commission" class="small" style="color: var(--warn)">{{ t('Commission not worked out: ', 'コミッション未計算: ') }}{{ c.commission.why.map(why).join(t(', ', '、')) }}</div>
          </div>
          <div class="right">
            <b :class="(c.res.finalJpy ?? c.res.marginJpy ?? 0) >= 0 ? 'up' : 'down'">{{ yen(c.res.finalJpy ?? c.res.marginJpy) }}</b>
            <span class="muted small">{{ c.res.finalJpy != null ? t('final margin', '最終利益') : t('before commission', '控除前') }}</span>
          </div>
        </div>
      </div>
    </template>

    <div v-if="pay" class="overlay" @click.self="pay = null">
      <div class="dialog" role="dialog" :aria-label="t('Record payment', '支払を記録')">
        <div class="row"><h2>{{ t('Record payment', '支払を記録') }}</h2><button class="btn ghost sm" @click="pay = null">{{ t('Close', '閉じる') }}</button></div>
        <div class="small muted">{{ pay.no }} · {{ pay.salesperson }} · <b>{{ yen(pay.amount_jpy) }}</b></div>
        <label class="f">{{ t('Day paid', '支払日') }}<input v-model="pay.date" type="date" /></label>
        <label class="f">{{ t('Paid in RM (optional)', 'RMでの支払額(任意)') }}<NumInput v-model="pay.rm" decimal /></label>
        <label class="f">{{ t('Bank reference', '振込参照番号') }}<input v-model="pay.ref" /></label>
        <div v-if="payErr" class="err">{{ payErr }}</div>
        <div><button class="btn" :disabled="busy" @click="savePay">{{ t('Save payment', '支払を保存') }}</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { carResult } from '@aim/core'

const db = useDb()
const { isAdmin } = useAuth()
const { t, yen, today, why, rm } = useJp()
const { rate, loadRate } = useRate()
const month = ref(today().slice(0, 7)), data = ref<any>(null), loading = ref(true), busy = ref(false), err = ref('')
const pay = ref<any>(null), payErr = ref('')
const inRm = (jpy: number) => (rate.value > 0 ? rm(jpy * rate.value) : '')
const car = (f: any) => [f.brand, f.model, f.mfg_year].filter(Boolean).join(' ')

const cars = computed(() => ((data.value?.cars || []) as any[]).map((c) => {
  const com: number | null = c.approval ? Number(c.approval.amount_jpy) : c.commission?.ok ? Number(c.commission.total) : null
  const costs = (c.costs as any[]).map((l) => ({ amountJpy: Number(l.amount_jpy), refundableJpy: Number(l.refundable_jpy) || 0, refundStatus: l.refund_status, confirmed: l.status === 'confirmed' }))
  return { ...c, com, res: carResult(c.file, costs, c.invoice, com) }
}))
const waiting = computed(() => cars.value.filter((c) => !c.approval && c.commission?.ok && c.commission.total > 0))
const sum = computed(() => ({
  final: cars.value.reduce((s, c) => s + (c.res.marginJpy == null ? 0 : c.res.marginJpy - (c.com || 0)), 0),
  commission: cars.value.reduce((s, c) => s + (c.com || 0), 0),
  open: cars.value.filter((c) => c.com == null).length,
  noMargin: cars.value.filter((c) => c.res.marginJpy == null).length,
  rolesRm: cars.value.reduce((s, c) => s + Number(c.roles_rm || 0), 0),
}))

let asked = 0
async function load() {
  if (!/^\d{4}-\d{2}$/.test(month.value)) return
  const mine = ++asked
  err.value = ''
  const r = await db.rpc('jp_boss', { p_month: month.value + '-01' })
  if (mine !== asked) return
  loading.value = false
  if (r.error) { err.value = r.error.message; data.value = null; return }
  data.value = r.data
}
async function run(fn: string, args: Record<string, unknown>) {
  busy.value = true; err.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  await load()
  if (error) err.value = error.message
}
async function approve(c: any) {
  const note = c.res.estimates ? t(' Some costs are still estimates, so the final figures may differ; the approved amount stays.', ' 概算の費用が残っているため、確定後に数字が変わる可能性があります。承認額は変わりません。') : ''
  if (!await askYes(t(`Approve ${yen(c.commission.total)} commission for ${c.salesperson}?`, `${c.salesperson}のコミッション ${yen(c.commission.total)} を承認しますか?`) + note, { title: c.file.no + ' ' + car(c.file), ok: t('Approve', '承認'), cancel: t('Not yet', 'まだ') })) return
  await run('jp_comm_approve', { p_file: c.file.id, p_expected: c.commission.total })
}
async function withdraw(u: any) {
  if (!await askYes(t('Take this approval back? The amount is worked out again from the car.', 'この承認を取り消しますか?金額は車両の内容から再計算されます。'), { title: u.no + ' ' + u.car, ok: t('Take back', '承認取消'), cancel: t('Keep it', 'そのままにする'), danger: true })) return
  await run('jp_comm_withdraw', { p_file: u.file_id })
}
function openPay(u: any) { pay.value = { ...u, date: today(), rm: rate.value > 0 ? Math.round(Number(u.amount_jpy) * rate.value * 100) / 100 : null, ref: '' }; payErr.value = '' }
async function savePay() {
  const p = pay.value
  payErr.value = !p.date ? t('Enter the day it was paid', '支払日を入力してください') : !p.ref.trim() ? t('Enter the bank reference', '振込参照番号を入力してください') : ''
  if (payErr.value) return
  busy.value = true
  const { error } = await db.rpc('jp_comm_paid', { p_file: p.file_id, p_paid_on: p.date, p_ref: p.ref.trim(), p_rm: p.rm })
  busy.value = false
  if (error) { payErr.value = error.message; return }
  pay.value = null; await load()
}
onMounted(async () => {
  if (!isAdmin.value) { await navigateTo('/car-progress', { replace: true }); return }
  loadRate().catch(() => {})
  await load()
})
</script>

<style scoped>
.tiles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; }
.tile { display: grid; gap: 4px; align-content: start; min-width: 0; }
.tile b { font-size: 20px; }
.line { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 12px; align-items: center; padding: 10px 0; border-bottom: 1px solid var(--line); }
.right { display: flex; flex-wrap: wrap; justify-content: flex-end; align-items: center; gap: 8px; max-width: 260px; text-align: right; }
.up { color: var(--ok); } .down { color: var(--bad); }
.overlay { position: fixed; inset: 0; background: rgba(0, 0, 0, .6); display: grid; place-items: center; z-index: 20; padding: 16px; overflow: auto; }
.dialog { background: var(--s1); border: 1px solid var(--line); border-radius: var(--r); padding: 20px; width: 100%; max-width: 420px; display: grid; grid-template-columns: minmax(0, 1fr); gap: 14px; max-height: calc(100vh - 32px); overflow: auto; }
.dialog .f { margin-top: 0; }
@media (max-width: 760px) { .tiles { grid-template-columns: 1fr 1fr; } }
@media (max-width: 560px) { .line { grid-template-columns: minmax(0, 1fr); } .right { justify-content: flex-start; text-align: left; max-width: none; } }
</style>
