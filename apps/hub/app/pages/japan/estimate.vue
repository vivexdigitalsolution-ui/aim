<template>
  <div>
    <JpNav />
    <h1>{{ t('Export cost estimate', '輸出費用見積') }}</h1>
    <p class="sub">{{ t('What it should cost to export a car bought at this auction house through this port, from the rates you entered. The car price is not included.', '登録した料金表から、指定の会場で落札した車両をこの港から輸出する費用を計算します。車両代は含みません。') }}</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else>
      <div class="card">
        <div class="grid2">
          <label class="f">{{ t('Auction house', 'オークション会場') }}<input v-model="house" list="jp-houses" /></label>
          <label class="f">{{ t('Port of loading', '積出港') }}<input v-model="port" list="jp-ports" /></label>
        </div>
        <datalist id="jp-houses"><option v-for="h in houses" :key="h" :value="h">{{ h }}</option></datalist>
        <datalist id="jp-ports"><option v-for="p in ports" :key="p" :value="p">{{ p }}</option></datalist>
        <p v-if="!rates.length" class="muted small" style="margin-top: 10px">{{ t('No rates yet.', '料金が未登録です。') }} <NuxtLink to="/japan/rates" class="ac">{{ t('Add the rates', '料金を登録する') }}</NuxtLink></p>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>{{ t('Logistics companies: inland and port', '物流業者の比較(陸送+港湾)') }}</h2>
        <div v-if="!q.companies.length" class="muted small" style="margin-top: 8px">{{ t('No company has a rate for this auction house and port.', 'この会場・港の料金がある業者はありません。') }}</div>
        <div v-for="(x, i) in q.companies" :key="x.party" class="co">
          <div style="min-width: 0"><b>{{ x.party }}</b> <span v-if="i === 0 && x.complete" class="chip ok">{{ t('Cheapest', '最安') }}</span>
            <div class="small muted">{{ t('Inland', '陸送') }} {{ yen(x.inlandJpy) }} · {{ t('Port', '港湾') }} {{ yen(x.portJpy) }}<template v-if="!x.complete"> · {{ t('a rate is missing', '料金が不足') }}</template></div>
          </div>
          <b>{{ yen(x.totalJpy) }}</b>
        </div>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2>{{ t('Estimate', '見積') }}</h2>
        <div class="kv"><span>{{ t('Inland and port', '陸送+港湾') }}<small v-if="q.companies[0]" class="muted"> {{ q.companies[0].party }}</small></span><b>{{ yen(q.companies[0]?.totalJpy ?? null) }}</b></div>
        <div v-for="(v, k) in q.fees" :key="k" class="kv"><span>{{ nameOf(k) }}</span><b>{{ yen(v) }}</b></div>
        <div class="kv total"><span>{{ t('Estimated export cost', '輸出費用の概算') }}</span><b>{{ yen(q.totalJpy) }}</b></div>
        <div v-if="rate > 0" class="kv"><span>{{ t('In RM at today’s rate', '本日レートのRM換算') }}</span><b>RM {{ Math.round(q.totalJpy * rate).toLocaleString('en-US') }}</b></div>
        <div class="kv"><span>{{ t('Relisting fee, only if the car is listed again', '再出品料(再出品時のみ)') }}</span><b>{{ yen(q.relistingJpy) }}</b></div>
        <p v-if="q.missing.length" class="small" style="color: var(--warn); margin-bottom: 0">{{ t('Not in the total, no rate yet: ', '料金未登録のため合計に含まれていません: ') }}{{ q.missing.map(nameOf).join(t(', ', '、')) }}</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { exportEstimate, type Rate } from '@aim/core'

const db = useDb()
const { t, item, yen, today } = useJp()
const { rate, loadRate } = useRate()
const rates = ref<Rate[]>([]), items = ref<any[]>([]), loading = ref(true), err = ref(''), house = ref(''), port = ref('')
const uniq = (k: 'venue' | 'port') => [...new Set(rates.value.map((r) => String(r[k] || '').trim()).filter(Boolean))].sort()
const houses = computed(() => uniq('venue')), ports = computed(() => uniq('port'))
const q = computed(() => exportEstimate(rates.value, house.value || null, port.value || null, today()))
const nameOf = (k: string | number) => (k === 'logistics' ? t('Inland and port', '陸送+港湾') : item(String(k), items.value.find((i) => i.key === k)?.label || String(k)))

onMounted(async () => {
  loadRate().catch(() => {})
  const [i, r] = await Promise.all([db.from('cost_items').select('*').order('sort'), db.from('rate_card').select('*').limit(2000)])
  if (i.error || r.error) err.value = (i.error || r.error)!.message
  items.value = i.data || []; rates.value = ((r.data || []) as any[]).map((x) => ({ ...x, amount_jpy: Number(x.amount_jpy) }))
  loading.value = false
})
</script>

<style scoped>
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.grid2 .f { margin-top: 0; } .grid2 input { width: 100%; }
.co, .kv { display: flex; justify-content: space-between; gap: 12px; padding: 8px 0; border-bottom: 1px solid var(--line); }
.kv b, .co > b { text-align: right; flex: none; }
.kv.total { border-top: 2px solid var(--tx); }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } }
</style>
