<template>
  <div>
    <JpNav />
    <h1>{{ t('Commission setup', 'コミッション設定') }}</h1>
    <p class="sub">{{ t('For each salesperson: a percentage of our mark-ups on a car, plus a fixed amount per car if you want one. The CIF mark-up is the CIF charged less freight and insurance paid; the inland mark-up is the inland charged less inland transport paid. A loss on one counts as nothing.', '営業担当ごとに、車両の上乗せ分に対する割合と、必要に応じて1台あたりの定額を設定します。CIF上乗せ分はCIF請求額から海上運賃・保険料を引いた額、陸送上乗せ分は陸送請求額から陸送費を引いた額です。マイナスの場合は0とします。') }}</p>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <template v-else-if="people">
      <div class="grid">
        <div v-for="p in people" :key="p.id" class="card" :aria-label="p.name">
          <label class="row" style="justify-content: flex-start; gap: 8px"><input v-model="p.set" type="checkbox" style="width: auto; height: auto" /> <b>{{ p.name }}</b> <span class="muted small">{{ p.set ? t('earns commission', 'コミッション対象') : t('no rates set', '未設定') }}</span></label>
          <div v-if="p.set" class="rates">
            <label class="f">{{ t('Body mark-up %', '車両上乗せ %') }}<NumInput v-model="p.body_pct" decimal /></label>
            <label class="f">{{ t('CIF mark-up %', 'CIF上乗せ %') }}<NumInput v-model="p.cif_pct" decimal /></label>
            <label class="f">{{ t('Inland mark-up %', '陸送上乗せ %') }}<NumInput v-model="p.inland_pct" decimal /></label>
            <label class="f">{{ t('Extra per car (¥)', '1台あたり定額 (¥)') }}<NumInput v-model="p.extra_jpy" /></label>
          </div>
        </div>
      </div>

      <div class="card" style="margin-top: 14px" :aria-label="t('Boss decision', '経営判断')">
        <h2>{{ t('Boss decision', '経営判断') }}</h2>
        <p class="muted small" style="margin: 6px 0 10px">{{ t('When a car is won well below a dealer’s offer and the winning price is hidden, we keep the difference. Switch this on only if that difference should also earn commission.', '落札価格が非開示で上限額より安く落札できた場合、差額は当社の利益になります。この差額にもコミッションを支払う場合のみオンにしてください。') }}</p>
        <label class="row" style="justify-content: flex-start; gap: 8px"><input v-model="settings.use_kept" type="checkbox" style="width: auto; height: auto" /> {{ t('Pay commission on the kept difference', '差額にもコミッションを支払う') }} <span class="chip" :class="settings.use_kept ? 'ok' : ''">{{ settings.use_kept ? t('On', 'オン') : t('Off', 'オフ') }}</span></label>
        <label v-if="settings.use_kept" class="f" style="max-width: 220px">{{ t('Percent of kept difference', '差額に対する割合 (%)') }}<NumInput v-model="settings.kept_pct" decimal /></label>
      </div>

      <div class="row wrap" style="gap: 10px; justify-content: flex-start; margin-top: 14px; align-items: center">
        <button class="btn" :disabled="busy" @click="save">{{ t('Save', '保存') }}</button>
        <span v-if="msg" class="okmsg">{{ msg }}</span>
      </div>
      <p class="muted small" style="margin-top: 10px">{{ t('New rates apply to cars not approved yet. An approved amount stays as approved.', '変更した率は未承認の車両に適用されます。承認済みの金額は変わりません。') }} {{ t('This is apart from the commission by role in Sales orders.', '「Sales orders」の役割別コミッションとは別の制度です。') }}</p>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin } = useAuth()
const { t } = useJp()
const people = ref<any[] | null>(null), settings = reactive<any>({ use_kept: false, kept_pct: null }), loading = ref(true), busy = ref(false), err = ref(''), msg = ref('')
const num = (v: unknown) => (v == null || v === '' ? null : Number(v))

async function load() {
  const r = await db.rpc('jp_comm_setup_get')
  loading.value = false
  if (r.error) { err.value = r.error.message; return }
  const d = r.data as any
  people.value = d.people.map((p: any) => ({ ...p, body_pct: num(p.body_pct), cif_pct: num(p.cif_pct), inland_pct: num(p.inland_pct), extra_jpy: num(p.extra_jpy) }))
  Object.assign(settings, { use_kept: !!d.settings.use_kept, kept_pct: Number(d.settings.kept_pct) || null })
}
async function save() {
  msg.value = ''
  const bad = people.value!.find((p) => p.set && [p.body_pct, p.cif_pct, p.inland_pct].some((v) => v != null && (v < 0 || v > 100)))
  err.value = bad || (settings.use_kept && !(settings.kept_pct > 0 && settings.kept_pct <= 100)) ? t('Percentages are from 0 to 100. With the kept difference switched on, type its percentage.', '割合は0〜100で入力してください。差額コミッションをオンにする場合は割合を入力してください。') : ''
  if (err.value) return
  busy.value = true
  const { error } = await db.rpc('jp_comm_setup_save', { p: {
    settings: { use_kept: settings.use_kept, kept_pct: settings.kept_pct ?? 0 },
    people: people.value!.map((p) => ({ id: p.id, set: p.set, body_pct: p.body_pct ?? 0, cif_pct: p.cif_pct ?? 0, inland_pct: p.inland_pct ?? 0, extra_jpy: p.extra_jpy ?? 0 })),
  } })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(); msg.value = t('Saved', '保存しました')
}
onMounted(async () => {
  if (!isAdmin.value) { await navigateTo('/car-progress', { replace: true }); return }
  await load()
})
</script>

<style scoped>
.rates { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; margin-top: 10px; }
.rates .f { margin-top: 0; min-width: 0; } .rates input { width: 100%; min-width: 0; }
@media (max-width: 640px) { .rates { grid-template-columns: 1fr 1fr; } }
</style>
