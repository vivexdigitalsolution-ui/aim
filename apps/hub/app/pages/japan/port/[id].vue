<template>
  <div>
    <JpNav />
    <BackLink :to="'/japan/' + route.params.id">{{ f ? f.no : t('Car file', '車両ファイル') }}</BackLink>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!f" class="card muted">{{ t('This file was not found.', 'ファイルが見つかりません。') }}</div>
    <template v-else>
      <h1>{{ f.no }} · {{ [f.brand, f.model, f.mfg_year].filter(Boolean).join(' ') }}</h1>
      <p class="sub">{{ t('At port', '港搬入') }} · {{ partyOf(f) }}<template v-if="f.party_phone"> · {{ f.party_phone }}</template> <span class="chip" :class="done ? 'ok' : 'warn'">{{ done ? t('Marked at port', '港搬入済み') : t('To complete', '未完了') }}</span></p>

      <div class="card">
        <JpPortStage :file="f" :stamp="stamp" @status="st = $event" @changed="reload" />
        <div class="prow">
          <template v-if="!done">
            <button type="button" class="btn pri" :disabled="busy || (!!st && !st.ok)" @click="mark">{{ t('Mark “At port” done', '「港搬入」を完了にする') }}</button>
            <span class="small muted">{{ t('The dealer is told when this step is marked.', 'このステップを完了にするとディーラーに通知されます。') }}</span>
            <span v-if="st && !st.ok" class="small bad">{{ t('Not ready: ', '未完了: ') }}{{ missing }}</span>
          </template>
          <template v-else>
            <span class="chip ok">{{ t('Marked at port', '港搬入済み') }}</span>
            <button type="button" class="btn ghost sm" :disabled="busy" @click="undo">{{ t('Undo this step', 'この完了を取り消す') }}</button>
          </template>
          <NuxtLink :to="'/japan/' + f.id" class="btn ghost sm">{{ t('Back to the car file', '車両ファイルへ戻る') }}</NuxtLink>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
// The work of the "At port" step on its own page, opened from the car file the way the invoice is.
const db = useDb()
const route = useRoute()
const { t, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const f = ref<any>(null), steps = ref<any[]>([]), st = ref<any>(null), loading = ref(true), busy = ref(false), err = ref(''), stamp = ref(0)
const done = computed(() => steps.value.some((s) => s.stage === 'at_port'))
const missing = computed(() => {
  const s = st.value; if (!s) return ''
  const m: string[] = []
  if (!s.photos) m.push(t('port photos', '港の写真')); if (!s.engine) m.push(t('engine number and photo', 'エンジン番号と写真')); if (!s.spares) m.push(t('spare parts', '付属品'))
  if (!s.plate_known) m.push(t('number plate / shaken (have or not)', 'ナンバー・車検の有無')); else if (!s.dereg) m.push(t('deregistration', '抹消登録'))
  if (!s.vessel) m.push(t('vessel booked', 'ブッキング')); if (!s.docs) m.push(t('car documents', '車両書類'))
  return m.join(', ')
})
async function load() {
  const id = String(route.params.id)
  const r = await db.from('car_files').select('*').eq('id', id).maybeSingle()
  if (r.error) { err.value = r.error.message; loading.value = false; return }
  f.value = r.data
  if (f.value) {
    const u = await db.from('order_updates').select('*').eq('file_id', id).order('created_at')
    steps.value = ((u.data as any[]) || []).filter((s) => (s.round ?? 1) === (Number(f.value.round) || 1))
  }
  loading.value = false
}
const reload = () => load()
async function mark() {
  busy.value = true; err.value = ''
  const { error } = await db.from('order_updates').insert({ file_id: f.value.id, stage: 'at_port' })
  if (error) err.value = error.message; else await load()
  busy.value = false
}
async function undo() {
  const last = steps.value.filter((s) => s.stage === 'at_port').at(-1); if (!last) return
  busy.value = true; err.value = ''
  const { error } = await db.from('order_updates').delete().eq('id', last.id)
  if (error) err.value = error.message; else await load()
  busy.value = false
}
onMounted(load)
</script>

<style scoped>
.prow { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; margin-top: 14px; padding-top: 14px; border-top: 1px solid var(--line); }
.btn.pri { background: var(--ac); border-color: var(--ac); color: #fff; }
.bad { color: var(--bad); }
</style>
