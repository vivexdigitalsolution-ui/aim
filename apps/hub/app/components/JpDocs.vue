<template>
  <div class="grid">
    <div class="card" :aria-label="t('Documents', '書類')">
      <h2>{{ t('Documents (soft copies)', '書類(データ)') }}</h2>
      <p class="muted small" style="margin: 4px 0 8px">{{ softOk ? t('The deposit is received: the dealer can open what is ticked.', '手付金入金済み:チェックした書類をディーラーが開けます。') : t('The dealer can open these once the invoice deposit is received and confirmed.', '請求書の手付金入金が確認されるとディーラーが開けるようになります。') }}</p>
      <div v-if="err" class="err" role="alert">{{ err }}</div>
      <div v-for="d in papers" :key="d.id" class="doc" :aria-label="d.name">
        <div class="info"><b>{{ d.name }}</b> <span v-if="!d.dealer_visible" class="chip">{{ t('Staff only', '社内のみ') }}</span><span v-else-if="!softOk" class="chip warn">{{ t('Held until deposit', '手付金入金まで保留') }}</span><div class="muted small">{{ kind(d.kind) }} · {{ String(d.created_at).slice(0, 10) }}</div></div>
        <div class="acts">
          <label class="see small"><input type="checkbox" :checked="d.dealer_visible" :disabled="busy" @change="see(d, ($event.target as HTMLInputElement).checked)" /> {{ t('Dealer can see', 'ディーラーに公開') }}</label>
          <button type="button" class="btn ghost sm" @click="open(d)">{{ t('Open', '開く') }}</button>
          <button type="button" class="btn ghost sm" :disabled="busy" @click="remove(d)">{{ t('Remove', '削除') }}</button>
        </div>
      </div>
      <p v-if="docs && !papers.length" class="muted small">{{ t('No documents yet.', '書類はまだありません。') }}</p>
      <div class="grid2" style="margin-top: 10px">
        <label class="f">{{ t('Kind of document', '書類の種類') }}<select v-model="newKind" @change="newSee = newKind !== 'auction_sheet'"><option v-for="k in KINDS" :key="k" :value="k">{{ kind(k) }}</option></select></label>
        <label class="f">{{ t('Add a document (PDF or photo)', '書類を追加 (PDF・写真)') }}<input type="file" accept="application/pdf,image/jpeg,image/png,image/webp" :disabled="busy" @change="addDoc" /></label>
      </div>
      <label class="see small" style="margin-top: 6px"><input v-model="newSee" type="checkbox" /> {{ t('The dealer may see it', 'ディーラーに公開する') }}</label>
    </div>

    <div class="card" :aria-label="t('Port photos', '港での写真')">
      <h2>{{ t('Port photos', '港での写真') }}</h2>
      <p class="muted small" style="margin: 4px 0 8px">{{ file.ap_id ? t('The dealer sees them straight away. Phone photos are made smaller before upload.', 'ディーラーにすぐ表示されます。写真は縮小してアップロードします。') : t('No dealer account is linked yet. Phone photos are made smaller before upload.', 'ディーラーアカウント未連携です。写真は縮小してアップロードします。') }}</p>
      <div v-if="photos.length" class="photos">
        <div v-for="d in photos" :key="d.id" class="photo">
          <button type="button" class="pic" :aria-label="t('Open', '開く') + ' ' + d.name" @click="open(d)"><img v-if="urls[d.path]" :src="urls[d.path]" :alt="d.name" /></button>
          <button type="button" class="x" :disabled="busy" :aria-label="t('Remove', '削除') + ' ' + d.name" @click="remove(d)">×</button>
        </div>
      </div>
      <label class="f" style="margin-top: 10px">{{ t('Add photos', '写真を追加') }}<input type="file" accept="image/*" multiple :disabled="busy" @change="addPhotos" /></label>
      <div v-if="progress" class="muted small">{{ progress }}</div>
      <div v-if="photoErr" class="err" role="alert">{{ photoErr }}</div>
    </div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ file: any; stamp: number }>()
const db = useDb()
const { t } = useJp()
const KINDS = ['export_cert', 'bl', 'inspection', 'auction_sheet', 'other'] as const
const NAMES: Record<string, [string, string]> = { export_cert: ['Export certificate', '輸出抹消仮登録証明書'], bl: ['Bill of lading', '船荷証券 (B/L)'], inspection: ['Inspection certificate', '検査証明書'], auction_sheet: ['Auction sheet', '出品票'], other: ['Other document', 'その他の書類'] }
const kind = (k: string) => (NAMES[k] ? t(NAMES[k]![0], NAMES[k]![1]) : k)
const docs = ref<any[] | null>(null), softOk = ref(false), busy = ref(false), err = ref(''), photoErr = ref(''), progress = ref(''), newKind = ref<string>('export_cert'), newSee = ref(true)
const urls = reactive<Record<string, string>>({})
const papers = computed(() => (docs.value || []).filter((d) => d.kind !== 'photo'))
const photos = computed(() => (docs.value || []).filter((d) => d.kind === 'photo'))
async function load() {
  const [r, m] = await Promise.all([db.from('car_docs').select('*').eq('file_id', props.file.id).order('created_at'), db.rpc('jp_file_money', { p_file: props.file.id })])
  if (r.error || m.error) { err.value = /car_docs|jp_file_money/.test((r.error || m.error)!.message) ? t('Run database file 96 first.', 'データベース更新96を先に実行してください。') : (r.error || m.error)!.message; return }
  docs.value = r.data || []; softOk.value = !!(m.data as any)?.soft_ok
  const need = photos.value.map((d) => d.path).filter((p) => !urls[p])
  if (need.length) for (const x of (await db.storage.from('car-files').createSignedUrls(need, 3600)).data || []) if (x.signedUrl && x.path) urls[x.path] = x.signedUrl
}
/** Put one file in the private store, then write it down. A file that cannot be written down is taken out again. */
async function put(body: Blob, fileName: string, k: string, name: string, visible: boolean) {
  if (body.size > 10 * 1024 * 1024) throw new Error(t('The file is larger than 10 MB', 'ファイルが10MBを超えています'))
  const path = `${props.file.id}/${Date.now()}-${Math.random().toString(36).slice(2, 7)}-${fileName.replace(/[^A-Za-z0-9._-]+/g, '_').slice(-60)}`
  const up = await db.storage.from('car-files').upload(path, body, { contentType: body.type })
  if (up.error) throw up.error
  const { error } = await db.rpc('car_doc_add', { p_file: props.file.id, p_kind: k, p_name: name, p_path: path, p_visible: visible })
  if (error) { await db.storage.from('car-files').remove([path]); throw error }
}
async function addDoc(ev: Event) {
  const input = ev.target as HTMLInputElement, f = input.files?.[0]
  if (!f) return
  busy.value = true; err.value = ''
  try {
    if (!['application/pdf', 'image/jpeg', 'image/png', 'image/webp'].includes(f.type)) throw new Error(t('Choose a PDF or a photo (JPG, PNG, WEBP)', 'PDFまたは写真 (JPG・PNG・WEBP) を選んでください'))
    await put(f, f.name, newKind.value, newKind.value === 'other' ? f.name.replace(/\.[^.]+$/, '') || 'Other document' : NAMES[newKind.value]![0], newSee.value)
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = false; input.value = '' }
}
async function addPhotos(ev: Event) {
  const input = ev.target as HTMLInputElement, files = [...(input.files || [])]
  if (!files.length) return
  busy.value = true; photoErr.value = ''
  const failed: string[] = []
  const before = photos.value.length
  for (const [i, f] of files.entries()) {
    progress.value = t(`Uploading ${i + 1} of ${files.length} ...`, `アップロード中 ${i + 1}/${files.length} ...`)
    try { await put(await shrinkPhoto(f), f.name.replace(/\.[^.]+$/, '') + '.jpg', 'photo', `Port photo ${before + i + 1}`, true) } catch (e: any) { failed.push(e.message) }
  }
  progress.value = ''; input.value = ''
  await load()
  busy.value = false
  photoErr.value = failed.join(' · ')
}
async function see(d: any, v: boolean) {
  busy.value = true; err.value = ''
  const { error } = await db.rpc('car_doc_set', { p_doc: d.id, p_visible: v })
  if (error) err.value = error.message
  await load()
  busy.value = false
}
async function remove(d: any) {
  if (!await askYes(t(`Remove "${d.name}"? The file is deleted.`, `「${d.name}」を削除しますか?ファイルは消去されます。`), { title: t('Remove', '削除'), ok: t('Remove', '削除'), cancel: t('Keep it', 'そのまま'), danger: true })) return
  busy.value = true; err.value = ''
  const { data, error } = await db.rpc('car_doc_remove', { p_doc: d.id })
  if (error) err.value = error.message
  else await db.storage.from('car-files').remove([data as string])
  await load()
  busy.value = false
}
async function open(d: any) { try { await openCarFile(db, d.path) } catch (e: any) { err.value = e.message } }
watch(() => props.stamp, load)
onMounted(load)
</script>

<style scoped>
.doc { display: flex; flex-wrap: wrap; gap: 8px 12px; justify-content: space-between; align-items: center; padding: 10px 0; border-bottom: 1px solid var(--line); }
.info { flex: 1 1 200px; min-width: 0; overflow-wrap: anywhere; }
.acts { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.see { display: inline-flex; gap: 6px; align-items: center; } .see input { width: auto; height: auto; }
.photos { display: grid; grid-template-columns: repeat(auto-fill, minmax(96px, 1fr)); gap: 8px; }
.photo { position: relative; aspect-ratio: 4 / 3; border-radius: 8px; overflow: hidden; background: var(--s2); }
.pic { display: block; width: 100%; height: 100%; padding: 0; border: 0; background: none; cursor: pointer; } .pic img { width: 100%; height: 100%; object-fit: cover; display: block; }
.x { position: absolute; top: 4px; right: 4px; width: 26px; height: 26px; border-radius: 50%; border: 0; background: rgba(0, 0, 0, .65); color: #fff; cursor: pointer; }
input[type=file] { max-width: 100%; }
</style>
