<template>
  <div>
    <JpNav />
    <h1>{{ t('Export rates', '輸出料金表') }}</h1>
    <p class="sub">{{ t('Auction and relisting fees by auction house; inland and port charges by logistics company; freight, insurance and the rest. A new price is a new line: the newest one that has started is used.', 'オークション手数料・再出品料は会場別、陸送費・港湾費用は物流業者別に登録します。海上運賃・保険料なども登録できます。料金変更は新しい行を追加してください(開始日が最新のものを使用)。') }}</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>

    <div class="card" style="margin-bottom: 14px">
      <h2>{{ t('Add a rate', '料金を追加') }}</h2>
      <div class="grid2">
        <label class="f">{{ t('Cost', '費目') }}<select v-model="nr.item_key"><option v-for="i in costItems" :key="i.key" :value="i.key">{{ item(i.key, i.label) }}</option></select></label>
        <label class="f">{{ t('Amount (¥)', '金額 (¥)') }}<NumInput v-model="nr.amount_jpy" /></label>
        <label class="f">{{ logistics ? t('Logistics company', '物流業者') : t('Company (optional)', '会社名(任意)') }}<input v-model="nr.party" list="jp-parties" /></label>
        <label class="f">{{ t('Auction house (empty = all)', 'オークション会場(空欄=全会場)') }}<input v-model="nr.venue" list="jp-houses" /></label>
        <label class="f">{{ t('Port (empty = all)', '港(空欄=全港)') }}<input v-model="nr.port" list="jp-ports" /></label>
        <label class="f">{{ t('Starts on', '適用開始日') }}<input v-model="nr.valid_from" type="date" /></label>
        <label class="f" style="grid-column: 1 / -1">{{ t('Note', 'メモ') }}<input v-model="nr.note" /></label>
      </div>
      <datalist id="jp-parties"><option v-for="x in uniq('party')" :key="x" :value="x">{{ x }}</option></datalist>
      <datalist id="jp-houses"><option v-for="x in uniq('venue')" :key="x" :value="x">{{ x }}</option></datalist>
      <datalist id="jp-ports"><option v-for="x in uniq('port')" :key="x" :value="x">{{ x }}</option></datalist>
      <div style="margin-top: 12px"><button class="btn" :disabled="busy" @click="add">{{ t('Add the rate', '料金を追加') }}</button></div>
    </div>

    <div class="row wrap" style="gap: 8px; margin-bottom: 10px; justify-content: flex-start">
      <select v-model="only" :aria-label="t('Show one cost', '費目で絞り込み')" style="max-width: 320px"><option value="">{{ t('All costs', 'すべての費目') }}</option><option v-for="i in costItems" :key="i.key" :value="i.key">{{ item(i.key, i.label) }}</option></select>
    </div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!shown.length" class="card muted">{{ t('No rates yet.', '料金が未登録です。') }}</div>
    <div v-else class="card">
      <div v-for="r in shown" :key="r.id" class="line" :class="{ old: r.valid_from > today() }">
        <div style="min-width: 0">
          <b>{{ labelOf(r.item_key) }}</b>
          <div class="small muted">{{ [r.party, r.venue || t('every auction house', '全会場'), r.port || t('every port', '全港'), t('from ', '開始 ') + r.valid_from, r.note].filter(Boolean).join(' · ') }}</div>
        </div>
        <b>{{ yen(r.amount_jpy) }}</b>
        <button type="button" class="btn ghost sm" :disabled="busy" :aria-label="t('Delete', '削除') + ' ' + labelOf(r.item_key)" @click="remove(r)">×</button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { t, item, yen, today } = useJp()
const rates = ref<any[]>([]), items = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref(''), only = ref('')
const nr = reactive({ item_key: 'land_transport', amount_jpy: null as number | null, party: '', venue: '', port: '', valid_from: today(), note: '' })
// money that comes back is typed on the car itself
const costItems = computed(() => items.value.filter((i) => i.kind !== 'refundable'))
const logistics = computed(() => nr.item_key === 'land_transport' || nr.item_key === 'port_charges')
const labelOf = (k: string) => item(k, items.value.find((i) => i.key === k)?.label || k)
const uniq = (k: 'party' | 'venue' | 'port') => [...new Set(rates.value.map((r) => String(r[k] || '').trim()).filter(Boolean))].sort()
const shown = computed(() => rates.value.filter((r) => !only.value || r.item_key === only.value))

async function load() {
  const r = await db.from('rate_card').select('*').order('item_key').order('valid_from', { ascending: false }).limit(2000)
  if (r.error) err.value = r.error.message
  rates.value = r.data || []; loading.value = false
}
async function add() {
  err.value = nr.amount_jpy == null ? t('Type the amount', '金額を入力してください') : logistics.value && !nr.party.trim() ? t('Type the logistics company', '物流業者を入力してください') : ''
  if (err.value) return
  busy.value = true
  const { error } = await db.from('rate_card').insert({ item_key: nr.item_key, amount_jpy: nr.amount_jpy, party: nr.party.trim() || null, venue: nr.venue.trim() || null, port: nr.port.trim() || null, valid_from: nr.valid_from || today(), note: nr.note.trim() || null })
  busy.value = false
  if (error) { err.value = error.message; return }
  Object.assign(nr, { amount_jpy: null, note: '' }); await load()
}
async function remove(r: any) {
  if (!await askYes(t('Delete this rate? To change a price, add a new line instead: the old one stays as history.', 'この料金を削除しますか?料金変更の場合は新しい行を追加してください(古い行は履歴として残ります)。'), { title: labelOf(r.item_key), ok: t('Delete', '削除'), cancel: t('Keep it', 'そのままにする'), danger: true })) return
  busy.value = true; err.value = ''
  const { error } = await db.from('rate_card').delete().eq('id', r.id)
  busy.value = false
  if (error) err.value = error.message
  else await load()
}
onMounted(async () => {
  const i = await db.from('cost_items').select('*').order('sort')
  if (i.error) err.value = i.error.message
  items.value = i.data || []
  await load()
})
</script>

<style scoped>
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-top: 10px; }
.grid2 .f { margin-top: 0; min-width: 0; } .grid2 input, .grid2 select { width: 100%; min-width: 0; }
.line { display: grid; grid-template-columns: minmax(0, 1fr) auto auto; gap: 12px; align-items: center; padding: 9px 0; border-bottom: 1px solid var(--line); }
.line.old { opacity: .6; }
@media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } }
</style>
