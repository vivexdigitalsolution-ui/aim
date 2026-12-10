<template>
  <div>
    <JpNav />
    <h1>{{ t('Refunds to come back', '還付管理') }}</h1>
    <p class="sub">{{ t('Consumption tax, recycle fee, automobile tax and anything else that should come back. They are not a cost while we wait. Mark "will not return" only when that is certain: it then counts against the car’s margin.', '消費税・リサイクル預託金・自動車税など、戻る予定の金額です。待っている間は費用に含めません。戻らないことが確定した場合のみ「戻らない」にしてください(利益から差し引かれます)。') }}</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div class="row wrap" style="gap: 8px; margin-bottom: 14px; justify-content: flex-start">
      <span v-for="x in tabs" :key="x.key" class="chip tag" :class="{ on: tab === x.key }" @click="tab = x.key">{{ x.label }} <small>{{ countOf(x.key) }}</small></span>
    </div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else>
      <div class="card sum"><span>{{ t('Still waiting', '還付待ち合計') }}</span><b>{{ yen(totalOf('waiting')) }}</b><span v-if="rate > 0" class="muted small">RM {{ Math.round(totalOf('waiting') * rate).toLocaleString('en-US') }}</span><span v-if="late" class="chip warn">{{ t(`${late} past the expected date`, `予定日超過 ${late}件`) }}</span></div>
      <div v-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
      <div class="grid">
        <div v-for="r in shown" :key="r.id" class="card">
          <div class="row" style="align-items: flex-start; gap: 10px">
            <div style="min-width: 0">
              <b>{{ item(r.item_key, r.label) }}</b>
              <div class="small"><NuxtLink :to="`/japan/${r.file_id}`" class="ac">{{ r.car_files?.no }}</NuxtLink> <span class="muted">{{ [r.car_files?.brand, r.car_files?.model, partyOf(r.car_files)].filter(Boolean).join(' · ') }}</span></div>
            </div>
            <b>{{ yen(r.refundable_jpy) }}</b>
          </div>
          <div class="fields">
            <label class="f">{{ t('Status', '状態') }}<select :value="r.refund_status" :disabled="busy" @change="setStatus(r, $event.target as HTMLSelectElement)"><option value="waiting">{{ t('Waiting', '還付待ち') }}</option><option value="returned">{{ t('Returned', '還付済み') }}</option><option value="lost">{{ t('Will not return', '戻らない') }}</option></select></label>
            <label class="f">{{ t('Expected date', '入金予定日') }}<input type="date" :value="r.refund_expected || ''" :disabled="busy" @change="save(r, { refund_expected: ($event.target as HTMLInputElement).value || null })" /></label>
            <label v-if="r.refund_status === 'returned'" class="f">{{ t('Date received', '入金日') }}<input type="date" :value="r.refund_received || ''" :disabled="busy" @change="save(r, { refund_received: ($event.target as HTMLInputElement).value || null })" /></label>
          </div>
          <div v-if="isLate(r)" class="small" style="color: var(--warn)">{{ t('Past the expected date', '予定日を過ぎています') }}</div>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { t, item, yen, today, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const { rate, loadRate } = useRate()
const rows = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), tab = ref('waiting')
// money can only be waited for on a car that was bought; anything already marked stays visible
const real = computed(() => rows.value.filter((r) => r.car_files?.result === 'won' || r.refund_status !== 'waiting'))
const tabs = computed(() => [{ key: 'waiting', label: t('Waiting', '還付待ち') }, { key: 'returned', label: t('Returned', '還付済み') }, { key: 'lost', label: t('Will not return', '戻らない') }, { key: 'all', label: t('All', 'すべて') }])
const inTab = (r: any, k: string) => k === 'all' || r.refund_status === k
const countOf = (k: string) => real.value.filter((r) => inTab(r, k)).length
const isLate = (r: any) => r.refund_status === 'waiting' && !!r.refund_expected && r.refund_expected < today()
const late = computed(() => real.value.filter(isLate).length)
const totalOf = (k: string) => real.value.filter((r) => inTab(r, k)).reduce((s, r) => s + Number(r.refundable_jpy), 0)
// waiting: the earliest expected date first, those without a date last
const shown = computed(() => real.value.filter((r) => inTab(r, tab.value)).sort((a, b) => String(a.refund_expected || '9999').localeCompare(String(b.refund_expected || '9999'))))

async function load() {
  const r = await db.from('order_costs').select('id,file_id,item_key,label,refundable_jpy,refund_status,refund_expected,refund_received,car_files!file_id(no,brand,model,party_name,result)').gt('refundable_jpy', 0).not('file_id', 'is', null).limit(5000)
  if (r.error) err.value = r.error.message
  rows.value = r.data || []; loading.value = false
}
async function save(r: any, patch: Record<string, unknown>) {
  busy.value = true; err.value = ''
  const { error } = await db.from('order_costs').update({ ...patch, updated_at: new Date().toISOString() }).eq('id', r.id)
  busy.value = false
  if (error) { err.value = error.message; return false }
  Object.assign(r, patch)
  return true
}
async function setStatus(r: any, el: HTMLSelectElement) {
  const v = el.value
  if (v === 'lost' && !await askYes(t('Is it certain that this money will not come back? It will count against the car’s margin.', 'この金額が戻らないことは確定していますか?車両の利益から差し引かれます。'),
    { title: t('Will not return', '戻らない'), ok: t('Yes, count it as a cost', '費用に計上する'), cancel: t('Keep waiting', '待つ'), danger: true })) { el.value = r.refund_status; return }
  if (!await save(r, { refund_status: v, refund_received: v === 'returned' ? r.refund_received || today() : null })) el.value = r.refund_status
}
onMounted(() => { loadRate().catch(() => {}); load() })
</script>

<style scoped>
.sum { display: flex; flex-wrap: wrap; gap: 10px; align-items: baseline; margin-bottom: 14px; }
.sum b { font-size: 19px; }
.fields { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px; margin-top: 10px; }
.fields .f { margin-top: 0; min-width: 0; } .fields input, .fields select { width: 100%; min-width: 0; }
@media (max-width: 560px) { .fields { grid-template-columns: 1fr; } }
</style>
