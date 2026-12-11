<template>
  <div>
    <JpNav />
    <h1>{{ t('Cash flow', '資金繰り') }}</h1>
    <p class="sub">{{ t('Money expected in and out from the car files. It is not your bank balance.', '車両ファイル上の入出金予定です。銀行残高ではありません。') }}</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else-if="rows">
      <div class="tiles">
        <div class="card tile" :aria-label="t('Coming in, next 30 days', '今後30日の入金予定')"><div class="muted small">{{ t('Coming in, next 30 days', '今後30日の入金予定') }}</div><b class="up">{{ yen(sum.in30) }}</b></div>
        <div class="card tile" :aria-label="t('Going out, next 30 days', '今後30日の支払予定')"><div class="muted small">{{ t('Going out, next 30 days', '今後30日の支払予定') }}</div><b class="down">{{ yen(sum.out30) }}</b></div>
        <div class="card tile" :aria-label="t('Difference', '差引')"><div class="muted small">{{ t('Difference', '差引') }}</div><b :class="sum.in30 - sum.out30 < 0 ? 'down' : 'up'">{{ yen(sum.in30 - sum.out30) }}</b></div>
        <div class="card tile" :aria-label="t('Floating', '未着金')"><div class="muted small">{{ t('Floating (sent, not cleared)', '未着金(送金済み)') }}</div><b>{{ yen(floatTotal) }}</b></div>
        <div class="card tile" :aria-label="t('Overdue', '期限超過')"><div class="muted small">{{ t('Overdue', '期限超過') }}</div><b :class="{ down: sum.overdue }">{{ sum.overdue }}</b><div v-if="sum.overdue" class="muted small">{{ t('in', '入金') }} {{ yen(sum.overdueIn) }} · {{ t('out', '支払') }} {{ yen(sum.overdueOut) }}</div></div>
      </div>
      <p v-if="sum.noDateIn || sum.noDateOut" class="muted small" style="margin-bottom: 10px">{{ t('Not in the figures above, because there is no due date yet', '期限未設定のため上の金額に含まれていません') }}: {{ t('in', '入金') }} {{ yen(sum.noDateIn) }} · {{ t('out', '支払') }} {{ yen(sum.noDateOut) }}</p>
      <div v-if="floating.length" class="card" :aria-label="t('Floating', '未着金')">
        <h2>{{ t('Floating', '未着金(送金済み・入金未確認)') }} <small class="muted">{{ yen(floatTotal) }}</small></h2>
        <p class="muted small">{{ t('Dealers have sent this money and the slip is kept, but Accounts have not confirmed it in our account yet. It is still inside Coming in above.', 'ディーラーが送金済みですが、口座での入金確認がまだです。上の入金予定にも含まれています。') }}</p>
        <div v-for="r in floating" :key="r.id" class="flrow"><span><b>{{ r.party }}</b> <span class="muted small">{{ r.file_no || '' }} {{ r.car }} · {{ r.what }} · {{ t('sent', '送金') }} {{ r.transfer_on }}<template v-if="!r.checked"> · {{ t('slip not checked', '未確認') }}</template></span></span><b>{{ yen(r.amount) }}</b></div>
      </div>
      <div class="card">
        <div class="row wrap" style="gap: 6px; justify-content: flex-start">
          <button v-for="x in FILTERS" :key="x.k" type="button" class="chip tag" :class="{ on: dir === x.k }" @click="dir = x.k">{{ t(x.en, x.ja) }}</button>
        </div>
        <template v-for="g in groups" :key="g.k">
          <h2 class="grp">{{ t(g.en, g.ja) }}</h2>
          <JpPayLine v-for="r in g.rows" :key="r.kind + r.id + r.what" :row="r" :today="today" show-car @changed="load" />
        </template>
        <p v-if="!groups.length" class="muted" style="margin-top: 12px">{{ t('Nothing here.', '該当はありません。') }}</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { cashBucket, cashTotals, CASH_BUCKETS, type CashBucket } from '@aim/core'

const db = useDb()
const { t, yen } = useJp()
const floating = ref<any[]>([]), floatTotal = computed(() => floating.value.reduce((a, r) => a + Number(r.amount), 0))
const rows = ref<any[] | null>(null), today = ref(''), loading = ref(true), err = ref(''), dir = ref<'all' | 'in' | 'out'>('all')
const FILTERS = [{ k: 'all' as const, en: 'All', ja: 'すべて' }, { k: 'in' as const, en: 'Money in', ja: '入金' }, { k: 'out' as const, en: 'Money out', ja: '支払' }]
const NAMES: Record<CashBucket, [string, string]> = { overdue: ['Overdue', '期限超過'], week: ['This week', '今週'], next: ['Next week', '来週'], later: ['Later', 'それ以降'], nodate: ['No due date yet', '期限未設定'], paid: ['Paid or received in the last 7 days', '直近7日の入出金'] }
const sum = computed(() => cashTotals(rows.value || [], today.value))
const groups = computed(() => CASH_BUCKETS.map((k) => ({ k, en: NAMES[k][0], ja: NAMES[k][1], rows: (rows.value || []).filter((r) => (dir.value === 'all' || r.dir === dir.value) && cashBucket(r, today.value) === k) })).filter((g) => g.rows.length))
async function load() {
  const { data, error } = await db.rpc('jp_cash')
  loading.value = false
  if (error) { err.value = /jp_cash/.test(error.message) ? t('Run database file 96 first.', 'データベース更新96を先に実行してください。') : error.message; return }
  err.value = ''
  const d = data as any
  floating.value = d.floating || []
  today.value = d.today; rows.value = (d.rows || []).map((r: any) => ({ ...r, amount: Number(r.amount) }))
}
onMounted(load)
</script>

<style scoped>
.flrow { display: flex; justify-content: space-between; gap: 12px; padding: 8px 0; border-top: 1px solid var(--line); }
.tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin-bottom: 12px; }
.tile b { font-size: 22px; display: block; margin-top: 4px; overflow-wrap: anywhere; }
.grp { font-size: 13px; color: var(--mu); margin: 16px 0 0; }
.up { color: var(--ok); } .down { color: var(--bad); }
@media (max-width: 720px) { .tiles { grid-template-columns: 1fr 1fr; } .tile b { font-size: 18px; } }
</style>
