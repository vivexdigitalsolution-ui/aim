<template>
  <div class="pl" :aria-label="aria">
    <div class="info">
      <b><template v-if="showCar && row.file_id"><NuxtLink :to="`/japan/${row.file_id}`" class="ac">{{ row.file_no }}</NuxtLink> {{ row.car }} · </template>{{ title }}</b>
      <span v-if="late" class="chip bad">{{ t('Overdue', '期限超過') }}</span>
      <span v-if="row.estimate && !row.paid_on" class="chip">{{ t('Estimate', '概算') }}</span>
      <div class="muted small">{{ sub }}</div>
    </div>
    <div class="acts">
      <b :class="row.dir === 'in' ? 'up' : 'down'">{{ row.dir === 'in' ? '+' : '-' }}{{ yen(row.amount) }}</b>
      <template v-if="row.kind === 'dealer'">
        <NuxtLink v-if="isStaff" :to="`/money/${row.order_id}`" class="btn ghost sm">{{ t('Record in invoice', '請求書で入金を記録') }}</NuxtLink>
        <span v-else class="muted small">{{ t('The Malaysia office records it', '入金はマレーシア側で記録') }}</span>
      </template>
      <span v-else-if="row.kind === 'received'" class="chip ok">{{ t('Received', '入金済み') }} {{ row.paid_on }}</span>
      <template v-else-if="row.paid_on">
        <span class="chip ok">{{ row.dir === 'in' ? t('Received', '入金済み') : t('Paid', '支払済み') }} {{ row.paid_on }}</span>
        <button type="button" class="btn ghost sm" :disabled="busy" @click="undo">{{ t('Undo', '取り消し') }}</button>
      </template>
      <button v-else-if="!form" type="button" class="btn ghost sm" @click="open">{{ row.dir === 'in' ? t('Date / received', '予定日・入金') : t('Due date / paid', '期限・支払') }}</button>
    </div>
    <form v-if="form && !row.paid_on" class="form" @submit.prevent="save">
      <label class="f">{{ row.kind === 'refund' ? t('Expected date', '入金予定日') : t('Due date', '支払期限') }}<input v-model="form.due" type="date" /></label>
      <label class="f">{{ row.dir === 'in' ? t('Date received', '入金日') : t('Date paid', '支払日') }}<input v-model="form.day" type="date" :max="today" /></label>
      <label v-if="row.kind !== 'refund'" class="f">{{ t('Bank reference (optional)', '振込参照番号(任意)') }}<input v-model="form.ref" /></label>
      <div class="btns">
        <button class="btn sm" :disabled="busy">{{ t('Save', '保存') }}</button>
        <button type="button" class="btn ghost sm" @click="form = null">{{ t('Cancel', 'キャンセル') }}</button>
      </div>
    </form>
    <div v-if="err" class="err" style="flex: 1 1 100%">{{ err }}</div>
  </div>
</template>

<script setup lang="ts">
// One payment: what we owe (car price, cost line), money coming back (refund), or what a dealer owes (from the invoice).
const props = defineProps<{ row: any; today: string; showCar?: boolean }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t, item, yen } = useJp()
const { isStaff } = useAuth()
const form = ref<{ due: string; day: string; ref: string } | null>(null), busy = ref(false), err = ref('')
const title = computed(() => {
  const r = props.row
  if (r.kind === 'car') return t('Winning price', '落札価格')
  if (r.kind === 'cost') return item(r.item_key, r.what)
  if (r.kind === 'refund') return item(r.item_key, r.what) + t(' refund', ' 還付')
  const money: Record<string, string> = { deposit: t('Deposit', '手付金'), balance: t('Balance', '残金'), booking: t('Booking', '予約金') }
  return money[r.what] || t('Payment', '入金')
})
const late = computed(() => !props.row.paid_on && !!props.row.due && props.row.due < props.today)
const sub = computed(() => {
  const r = props.row
  const who = r.party ? (r.dir === 'in' ? t('from ', '入金元 ') : t('to ', '支払先 ')) + r.party : ''
  const when = r.paid_on ? '' : r.due ? t('due ', '期限 ') + r.due : t('no due date', '期限未設定')
  return [props.showCar && !r.file_id ? r.car : '', who, when].filter(Boolean).join(' · ')
})
const aria = computed(() => [props.showCar ? props.row.file_no : '', title.value].filter(Boolean).join(' '))
function open() { err.value = ''; form.value = { due: props.row.due || '', day: '', ref: '' } }
async function write(due: string | null, day: string | null, refNo: string | null) {
  const r = props.row
  busy.value = true; err.value = ''
  const { error } = r.kind === 'refund'
    ? await db.from('order_costs').update({ refund_expected: due, refund_received: day, refund_status: day ? 'returned' : 'waiting' }).eq('id', r.id)
    : await db.rpc('jp_pay_set', { p_kind: r.kind, p_id: r.id, p_due: due, p_paid_on: day, p_ref: refNo })
  busy.value = false
  if (error) { err.value = error.message; return }
  form.value = null; emit('changed')
}
async function save() {
  const f = form.value!
  if (f.day && f.day > props.today) { err.value = t('The date cannot be in the future', '未来の日付は指定できません'); return }
  await write(f.due || null, f.day || null, f.ref.trim() || null)
}
async function undo() {
  const out = props.row.dir === 'out'
  if (!await askYes(out ? t('Mark this as not paid again?', '未払いに戻しますか?') : t('Mark this as not received again?', '未入金に戻しますか?'), { title: t('Undo', '取り消し'), ok: t('Yes, undo', '取り消す'), cancel: t('Keep it', 'そのまま') })) return
  await write(props.row.due || null, null, null)
}
</script>

<style scoped>
.pl { display: flex; flex-wrap: wrap; gap: 8px 12px; justify-content: space-between; align-items: center; padding: 10px 0; border-bottom: 1px solid var(--line); }
.pl:last-child { border-bottom: 0; }
.info { flex: 1 1 220px; min-width: 0; overflow-wrap: anywhere; }
.info .chip { margin-left: 6px; }
.acts { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.acts a.btn { display: inline-flex; align-items: center; }
.form { flex: 1 1 100%; display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 10px; align-items: end; }
.form .f { margin: 0; min-width: 0; } .form input { width: 100%; min-width: 0; }
.btns { display: flex; gap: 8px; }
.up { color: var(--ok); } .down { color: var(--bad); }
</style>
