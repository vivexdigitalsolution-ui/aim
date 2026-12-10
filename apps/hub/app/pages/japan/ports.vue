<template>
  <div>
    <JpNav />
    <h1>{{ t('Ports & shippers', '港・船会社') }}</h1>
    <p class="sub">{{ t('Shipping companies and ports are created here once, then chosen on each car file. Nobody types them again, so the same company is never spelled two ways.', '船会社と積出港はここで一度登録し、各車両ファイルで選択します。表記ゆれを防ぎます。') }}</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>{{ t('Loading ...', '読み込み中 ...') }}</div>
    <div v-else class="grid">
      <div v-for="g in GROUPS" :key="g.kind" class="card" :aria-label="t(g.en, g.ja)">
        <h2>{{ t(g.en, g.ja) }}</h2>
        <form class="row wrap add" @submit.prevent="add(g.kind)">
          <input v-model="typed[g.kind]" :placeholder="t(g.holderEn, g.holderJa)" :aria-label="t('New name', '新しい名前') + ' ' + t(g.en, g.ja)" />
          <button class="btn sm" :disabled="busy || !typed[g.kind].trim()">{{ t('Add', '追加') }}</button>
        </form>
        <div v-for="r in of(g.kind)" :key="r.id" class="item" :class="{ off: !r.active }">
          <template v-if="editing === r.id">
            <input v-model="newName" :aria-label="t('Name', '名前')" @keyup.enter="rename(r)" />
            <button class="btn sm" :disabled="busy || !newName.trim()" @click="rename(r)">{{ t('Save', '保存') }}</button>
            <button class="btn ghost sm" @click="editing = ''">{{ t('Cancel', 'キャンセル') }}</button>
          </template>
          <template v-else>
            <b class="name">{{ r.name }}</b>
            <span v-if="!r.active" class="chip">{{ t('Hidden', '非表示') }}</span>
            <span class="gap" />
            <button class="btn ghost sm" :disabled="busy" @click="editing = r.id; newName = r.name">{{ t('Rename', '名前を変更') }}</button>
            <button class="btn ghost sm" :disabled="busy" @click="toggle(r)">{{ r.active ? t('Hide', '非表示にする') : t('Show again', '再表示') }}</button>
          </template>
        </div>
        <div v-if="!of(g.kind).length" class="muted small">{{ t('None yet.', 'まだありません。') }}</div>
      </div>
    </div>
    <p class="muted small" style="margin-top: 10px">{{ t('Hiding keeps what is already saved on a car file; it only stops the name being offered for new ones. A new name is spelled once and chosen from then on.', '非表示にしても保存済みの車両ファイルはそのままです。新しい選択肢に出なくなるだけです。') }}</p>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { t } = useJp()
const GROUPS = [
  { kind: 'company', en: 'Shipping companies', ja: '船会社・フォワーダー', holderEn: 'New shipping company', holderJa: '新しい船会社' },
  { kind: 'port', en: 'Ports of loading', ja: '積出港', holderEn: 'New port, e.g. YOKOHAMA, JAPAN', holderJa: '新しい港(例: YOKOHAMA, JAPAN)' },
]
const rows = ref<any[]>([]), loading = ref(true), busy = ref(false), err = ref('')
const typed = reactive<Record<string, string>>({ company: '', port: '' })
const editing = ref(''), newName = ref('')
const of = (k: string) => rows.value.filter((r) => r.kind === k)
async function load() {
  const r = await db.from('jp_lists').select('*').order('name')
  if (r.error) err.value = /jp_lists/.test(r.error.message) ? t('Run database file 98 first.', 'データベース更新98を先に実行してください。') : r.error.message
  else rows.value = r.data || []
  loading.value = false
}
async function run(p: Promise<{ error: any }>) {
  busy.value = true; err.value = ''
  const { error } = await p
  busy.value = false
  if (error) { err.value = error.message; return false }
  await load(); return true
}
async function add(kind: string) { if (await run(db.rpc('jp_list_add', { p_kind: kind, p_name: typed[kind] }) as any)) typed[kind] = '' }
async function rename(r: any) { if (await run(db.rpc('jp_list_set', { p_id: r.id, p_name: newName.value, p_active: r.active }) as any)) editing.value = '' }
async function toggle(r: any) {
  if (r.active && !await askYes(t(`Hide ${r.name}? It stays on the car files that already use it.`, `${r.name} を非表示にしますか?既存の車両ファイルには残ります。`), { title: t('Hide', '非表示'), ok: t('Hide', '非表示にする'), cancel: t('Keep it', 'そのまま') })) return
  await run(db.rpc('jp_list_set', { p_id: r.id, p_name: r.name, p_active: !r.active }) as any)
}
onMounted(load)
</script>

<style scoped>
.grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 14px; align-items: start; }
.add { gap: 8px; margin: 8px 0 10px; flex-wrap: nowrap; } .add input { flex: 1; min-width: 0; }
.item { display: flex; align-items: center; gap: 8px; padding: 8px 0; border-bottom: 1px solid var(--line); flex-wrap: wrap; }
.item.off .name { opacity: .55; } .name { overflow-wrap: anywhere; min-width: 0; } .gap { flex: 1; }
.item input { flex: 1; min-width: 140px; }
</style>
