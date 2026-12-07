<template>
  <div class="df">
    <div v-for="x in files" :key="x.id" class="got">
      <button type="button" class="open" :title="x.name" @click="open(x)">✓ {{ short(x.name) }}</button>
      <button type="button" class="del" :aria-label="t('Remove', '削除') + ' ' + x.name" @click="del(x)">×</button>
    </div>
    <label v-if="costId" class="drop" :class="{ over, busy }" @dragover.prevent="over = true" @dragleave="over = false" @drop.prevent="onDrop">
      <input type="file" accept="application/pdf,image/*" hidden :aria-label="label" @change="onPick" />
      <template v-if="busy">{{ t('Uploading ...', '送信中 ...') }}</template>
      <template v-else>⬆ {{ files.length ? t('Add another', '追加') : kind === 'invoice' ? t('Drop invoice', '請求書') : t('Drop receipt', '領収書') }}</template>
    </label>
    <span v-else class="small muted">{{ t('Save the cost first', '先に保存') }}</span>
    <div v-if="err" class="small bad">{{ err }}</div>
  </div>
</template>

<script setup lang="ts">
// One place to drop the supplier's invoice or our transfer receipt of a cost. The file goes to the private store in Cloudflare R2; the database keeps its name and path.
const props = defineProps<{ costId: string | null; kind: 'invoice' | 'receipt'; files: any[] }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t } = useJp()
const over = ref(false), busy = ref(false), err = ref('')
const label = computed(() => (props.kind === 'invoice' ? t('Invoice file', '請求書ファイル') : t('Receipt file', '領収書ファイル')))
const base = () => (useRuntimeConfig().public as any).filesUrl || 'https://files.paw-j.com'
const short = (n: string) => (n.length > 18 ? n.slice(0, 15) + '…' : n)
const token = async () => (await db.auth.getSession()).data.session?.access_token

const OK = ['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif']
async function upload(f: File) {
  err.value = ''
  if (!OK.includes(f.type)) { err.value = t('Only a PDF or a picture', 'PDFまたは画像のみ'); return }
  if (f.size > 25 * 1024 * 1024) { err.value = t('The file is over 25 MB', '25MBを超えています'); return }
  busy.value = true
  try {
    const safe = f.name.replace(/[^A-Za-z0-9._-]/g, '_').slice(-70)
    const path = `costs/${props.costId}/${props.kind}-${Date.now()}-${safe}`
    const res = await fetch(`${base()}/f/${path}`, { method: 'PUT', headers: { authorization: `Bearer ${await token()}`, 'content-type': f.type }, body: f })
    if (!res.ok) throw new Error(res.status === 403 ? t('Not allowed', '権限がありません') : res.status === 413 ? t('The file is over 25 MB', '25MBを超えています') : await res.text())
    const r = await db.rpc('cost_file_add', { p_cost: props.costId, p_kind: props.kind, p_name: f.name, p_path: path, p_size: f.size })
    if (r.error) throw r.error
    emit('changed')
  } catch (e: any) { err.value = e.message || String(e) } finally { busy.value = false }
}
function onDrop(e: DragEvent) { over.value = false; const f = e.dataTransfer?.files?.[0]; if (f) upload(f) }
function onPick(e: Event) { const el = e.target as HTMLInputElement; const f = el.files?.[0]; el.value = ''; if (f) upload(f) }

async function open(x: any) {
  err.value = ''
  try {
    const res = await fetch(`${base()}/f/${x.path}`, { headers: { authorization: `Bearer ${await token()}` } })
    if (!res.ok) throw new Error(t('The file could not be opened', 'ファイルを開けません'))
    const url = URL.createObjectURL(await res.blob())
    window.open(url, '_blank')
    setTimeout(() => URL.revokeObjectURL(url), 120_000)
  } catch (e: any) { err.value = e.message }
}
async function del(x: any) {
  if (!await askYes(t(`Remove ${x.name}?`, `${x.name} を削除しますか?`), { title: t('Remove file', 'ファイルを削除'), ok: t('Remove', '削除'), cancel: t('Keep', '残す'), danger: true })) return
  err.value = ''
  const r = await db.rpc('cost_file_remove', { p_id: x.id })
  if (r.error) { err.value = r.error.message; return }
  try { await fetch(`${base()}/f/${r.data}`, { method: 'DELETE', headers: { authorization: `Bearer ${await token()}` } }) } catch { /* the record is gone; a stray private file is harmless */ }
  emit('changed')
}
</script>

<style scoped>
.df { display: grid; gap: 4px; justify-items: start; }
.got { display: flex; gap: 4px; align-items: center; max-width: 100%; }
.open { background: #12261b; border: 1px solid #245a3b; color: var(--ok); border-radius: 9px; padding: 4px 9px; font-size: 12px; cursor: pointer; transition: all .18s; }
.open:hover { background: var(--ac); border-color: var(--ac); color: #fff; }
.del { background: none; border: 0; color: var(--mu); cursor: pointer; font-size: 15px; padding: 0 4px; } .del:hover { color: var(--bad); }
.drop { display: inline-flex; align-items: center; justify-content: center; border: 1.5px dashed var(--line); border-radius: 9px; padding: 5px 10px; font-size: 12px; color: var(--mu); cursor: pointer; transition: all .18s; min-width: 96px; }
.drop:hover, .drop.over { border-color: var(--ac); color: var(--ac); background: #2a1a12; }
.drop.busy { opacity: .6; pointer-events: none; }
.bad { color: var(--bad); }
</style>
