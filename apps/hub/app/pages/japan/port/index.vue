<template>
  <div>
    <JpNav />
    <h1>{{ t('Port', '港') }}</h1>
    <p class="sub">{{ t('Every car on its way to the port: what each one still needs. Click a car to open its port page.', '港へ向かう全車両と、それぞれの未完了項目。車両をクリックすると港ページが開きます。') }}</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px; justify-content: flex-start">
      <span v-for="x in tabs" :key="x.key" class="chip tag" :class="{ on: tab === x.key }" @click="tab = x.key">{{ x.label }} <small>{{ count(x.key) }}</small></span>
      <span class="grow" />
      <input v-model="q" :placeholder="t('Search car, dealer, number', '車両・ディーラー・番号で検索')" style="max-width: 260px" />
    </div>

    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else-if="!shown.length" class="card muted">{{ t('Nothing here.', '該当なし') }}</div>
    <div v-else class="ptl">
      <div class="pth" aria-hidden="true"><span>{{ t('Car', '車両') }}</span><span>{{ t('What is done', '進捗') }}</span><span>{{ t('Vessel', '船') }}</span><span /></div>
      <NuxtLink v-for="r in shown" :key="r.id" :to="'/japan/port/' + r.id" class="ptr">
        <div class="ptc" :data-l="t('Car', '車両')">
          <b>{{ [r.brand, r.model, r.mfg_year].filter(Boolean).join(' ') }}</b>
          <div class="muted small">{{ r.no }} · {{ partyOf(r) }}</div>
          <span v-if="!r.at_port_on && !r.deposit_in" class="chip warn">{{ t('Waiting for deposit', '手付金待ち') }}</span>
        </div>
        <div class="ptk" :data-l="t('What is done', '進捗')">
          <span v-for="k in KEYS" :key="k.key" class="chip" :class="ok(r, k.key) ? 'ok' : 'warn'">{{ ok(r, k.key) ? '✓' : '•' }} {{ t(k.en, k.ja) }}</span>
        </div>
        <div class="ptv small" :data-l="t('Vessel', '船')">
          <template v-if="r.vessel"><b>{{ r.vessel }}</b><div class="muted">{{ t('ETD ', 'ETD ') }}{{ when(r.etd, r.etd_month) }}</div></template>
          <span v-else class="muted">{{ t('Not booked', '未手配') }}</span>
        </div>
        <svg class="ptchev" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9.500 5 7 7-7 7" /></svg>
      </NuxtLink>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { t, partyOf, loadCompany } = useJp()
onMounted(() => { loadCompany() })
const KEYS = [{ key: 'photos', en: 'Photos', ja: '写真' }, { key: 'engine', en: 'Engine no.', ja: 'エンジン番号' }, { key: 'spares', en: 'Spares', ja: '付属品' }, { key: 'dereg', en: 'Plate / shaken', ja: 'ナンバー・車検' }, { key: 'vessel', en: 'Vessel', ja: '船' }, { key: 'docs', en: 'Documents', ja: '書類' }]
const rows = ref<any[]>([]), loading = ref(true), err = ref(''), tab = ref('todo'), q = ref('')
const ok = (r: any, k: string) => !!r.at_port_on || !!r.status?.[k]
const tabs = computed(() => [{ key: 'todo', label: t('To do', '未完了') }, { key: 'done', label: t('Done', '完了') }])
const inTab = (r: any, k: string) => (k === 'done') === !!r.at_port_on
const count = (k: string) => rows.value.filter((r) => inTab(r, k)).length
const shown = computed(() => {
  const s = q.value.trim().toLowerCase()
  return rows.value.filter((r) => inTab(r, tab.value) && (!s || [r.no, r.brand, r.model, r.party_name, partyOf(r), r.vessel].some((v) => String(v || '').toLowerCase().includes(s))))
})
const when = (d: string | null, month: boolean) => (!d ? '—' : month ? String(d).slice(0, 7) : String(d))
onMounted(async () => {
  const r = await db.rpc('port_list')
  if (r.error) err.value = /port_list|port_status/.test(r.error.message) ? t('Run database files 136 and 138 first.', 'データベース更新136と138を先に実行してください。') : r.error.message
  else rows.value = (r.data as any[]) || []
  loading.value = false
})
</script>

<style scoped>
.ptl { display: grid; gap: 8px; }
.pth, .ptr { display: grid; grid-template-columns: minmax(200px, 1.4fr) minmax(300px, 2.6fr) minmax(130px, 1fr) 24px; gap: 14px; align-items: center; }
.pth { padding: 0 16px; color: var(--mu); font-size: 11.5px; letter-spacing: .06em; text-transform: uppercase; }
.ptr { padding: 12px 16px; border: 1px solid var(--line); border-radius: 12px; background: var(--s1, rgba(255, 255, 255, .03)); color: inherit; text-decoration: none; transition: border-color .18s, background .18s; }
.ptr:hover { border-color: var(--ac); background: var(--acbg, #2a1a12); }
.ptc { display: grid; gap: 2px; justify-items: start; min-width: 0; }
.ptk { display: flex; flex-wrap: wrap; gap: 6px; }
.ptv b { display: block; overflow-wrap: anywhere; }
.ptchev { width: 22px; height: 22px; color: var(--ac); }
@media (max-width: 1000px) {
  .pth { display: none; }
  .ptr { grid-template-columns: 1fr 24px; gap: 8px 12px; }
  .ptc, .ptk, .ptv { grid-column: 1; }
  .ptchev { grid-column: 2; grid-row: 1 / span 3; align-self: center; }
  .ptk, .ptv { padding-top: 8px; border-top: 1px solid var(--line); }
}
</style>
