<template>
  <div class="ps" :aria-label="t('At port: what to do', '港での作業')">
    <div v-if="err" class="err" role="alert">{{ err }}</div>

    <!-- 1. port photos -->
    <section class="pssec">
      <header><h3>1. {{ t('Port photos', '港での写真') }}</h3><span class="chip" :class="st?.photos ? 'ok' : 'warn'">{{ st?.photos ? t('Done', '完了') + ' · ' + st.photo_n : t('To do', '未完了') }}</span></header>
      <div v-if="photos.length" class="psphotos">
        <div v-for="d in photos" :key="d.id" class="psphoto">
          <button type="button" class="pspic" :aria-label="t('Open', '開く') + ' ' + d.name" @click="open(d)"><img v-if="urls[d.path]" :src="urls[d.path]" :alt="d.name" /></button>
          <button type="button" class="psx" :disabled="busy" :aria-label="t('Remove', '削除') + ' ' + d.name" @click="removeDoc(d)">×</button>
        </div>
      </div>
      <FileDrop accept="image/*" multiple :disabled="busy" @change="onPhotos" />
      <p class="muted small">{{ t('Kept in R2 in the folder of this car (' + file.no + ' / port-photos). The dealer sees them straight away. Phone photos are made smaller before upload.', 'R2のこの車両フォルダ(' + file.no + ' / port-photos)に保存されます。ディーラーにすぐ表示されます。写真は縮小してアップロードします。') }}</p>
      <div v-if="progress" class="muted small">{{ progress }}</div>
    </section>

    <!-- 2. engine number -->
    <section class="pssec">
      <header><h3>2. {{ t('Engine number', 'エンジン番号') }}</h3><span class="chip" :class="st?.engine ? 'ok' : 'warn'">{{ st?.engine ? t('Done', '完了') : t('To do', '未完了') }}</span></header>
      <div class="psgrid">
        <label class="f">{{ t('Engine number', 'エンジン番号') }}<input v-model="engineNo" autocomplete="off" /></label>
        <div class="f">{{ t('Photo of the engine number', 'エンジン番号の写真') }}
          <div v-for="d in enginePhotos" :key="d.id" class="psgot"><button type="button" class="psopen" @click="open(d)">✓ {{ short(d.name) }}</button><button type="button" class="psdel" :disabled="busy" :aria-label="t('Remove', '削除')" @click="removeDoc(d)">×</button></div>
          <FileDrop accept="image/*,application/pdf" :disabled="busy" @change="onEngine" />
        </div>
      </div>
      <div class="psact"><button type="button" class="btn sm" :disabled="busy" @click="saveEngine">{{ t('Save engine number', 'エンジン番号を保存') }}</button><span v-if="msg.engine" class="okmsg">{{ msg.engine }}</span></div>
      <p class="muted small">{{ t('The engine number is also on the car file. If it is saved before the invoice, the invoice form and the printed invoice take it from here.', 'エンジン番号は車両ファイルにも反映されます。請求書作成前に保存すると、請求書の入力欄と印刷に反映されます。') }}</p>
    </section>

    <!-- 3. spares -->
    <section class="pssec">
      <header><h3>3. {{ t('Spare key, gear knob, carpet and manual book', 'スペアキー・シフトノブ・マット・取扱説明書') }}</h3><span class="chip" :class="st?.spares ? 'ok' : 'warn'">{{ st?.spares ? t('Done', '完了') : t('To do', '未完了') }}</span></header>
      <div class="psspares">
        <div v-for="x in SPARES" :key="x.k" class="psspare">
          <span>{{ t(x.en, x.ja) }}</span>
          <select v-model="sp[x.k]" :aria-label="t(x.en, x.ja)"><option value="none">{{ t('Not available', 'なし') }}</option><option value="avail">{{ t('Available, not received yet', 'あり・未受領') }}</option><option value="recv">{{ t('Received on hand', '受領済み') }}</option></select>
        </div>
      </div>
      <div class="psact"><button type="button" class="btn sm" :disabled="busy" @click="saveSpares">{{ t('Save', '保存') }}</button><span v-if="msg.spares" class="okmsg">{{ msg.spares }}</span></div>
    </section>

    <!-- 4. plate and shaken -->
    <section class="pssec">
      <header><h3>4. {{ t('Number plate and shaken deregistration', 'ナンバープレートと車検の抹消登録') }}</h3><span class="chip" :class="st?.dereg ? 'ok' : 'warn'">{{ st?.dereg ? t('Done', '完了') : t('To do', '未完了') }}</span></header>
      <div class="psradios" role="radiogroup" :aria-label="t('Alive shaken and number plate', '有効な車検・ナンバープレート')">
        <label :class="{ on: plate === 'have' }"><input v-model="plate" type="radio" value="have" /> {{ t('Have an alive shaken / number plate', '有効な車検・ナンバーあり') }}</label>
        <label :class="{ on: plate === 'none' }"><input v-model="plate" type="radio" value="none" /> {{ t('Don’t have', 'なし') }}</label>
      </div>
      <template v-if="plate === 'have'">
        <label class="pschk"><input v-model="dereg.done" type="checkbox" /> {{ t('Deregistration process done', '抹消登録の手続き完了') }}</label>
        <div v-if="dereg.done" class="psgrid">
          <label class="f">{{ t('Date done', '完了日') }}<input v-model="dereg.on" type="date" :max="today" /></label>
          <label class="f">{{ t('Done by (Japan staff)', '担当者(日本スタッフ)') }}
            <select v-model="dereg.by"><option value="">{{ t('Choose', '選択') }}</option><option v-for="n in staffNames" :key="n" :value="n">{{ n }}</option></select>
          </label>
        </div>
      </template>
      <p v-else-if="plate === 'none'" class="muted small">{{ t('Nothing to deregister for this car.', 'この車両は抹消登録の対象がありません。') }}</p>
      <p v-else class="muted small">{{ t('Say whether the car has an alive shaken / number plate. Deregistration is needed only when it does.', '有効な車検・ナンバーがあるか選択してください。ある場合のみ抹消登録が必要です。') }}</p>
      <div class="psact"><button type="button" class="btn sm" :disabled="busy || !plate" @click="saveDereg">{{ t('Save', '保存') }}</button><span v-if="msg.dereg" class="okmsg">{{ msg.dereg }}</span></div>
    </section>

    <!-- 5. vessel -->
    <section class="pssec">
      <header><h3>5. {{ t('Vessel booked', '船のブッキング') }}</h3><span class="chip" :class="st?.vessel ? 'ok' : 'warn'">{{ st?.vessel ? t('Done', '完了') : t('To do', '未完了') }}</span></header>
      <div class="psgrid">
        <label class="f">{{ t('Logistics company', '物流会社') }}
          <select v-model="v.company"><option value="">—</option><option v-for="n in names('company', v.company)" :key="n" :value="n">{{ n }}</option></select>
        </label>
        <label class="f">{{ t('Vessel name', '船名') }}<input v-model="v.vessel" autocomplete="off" /></label>
        <label class="f">{{ t('Date booked', 'ブッキング日') }}<input v-model="v.booked_on" type="date" :max="today" /></label>
        <label class="f">{{ t('Port of loading (optional)', '積出港(任意)') }}
          <select v-model="v.port"><option value="">—</option><option v-for="n in names('port', v.port)" :key="n" :value="n">{{ n }}</option></select>
        </label>
        <label class="f">{{ t('ETD (expected shipment)', 'ETD(出港予定)') }}<input v-model="v.etd" :type="vm.etd ? 'month' : 'date'" /></label>
        <label class="f">{{ t('ETA (expected arrival)', 'ETA(到着予定)') }}<input v-model="v.eta" :type="vm.eta ? 'month' : 'date'" /></label>
      </div>
      <div class="psact"><button type="button" class="btn sm" :disabled="busy" @click="saveVessel">{{ t('Save vessel booking', 'ブッキングを保存') }}</button><span v-if="msg.vessel" class="okmsg">{{ msg.vessel }}</span></div>
      <p class="muted small">{{ t('The company is chosen from the list. To add one we use, go to', '会社はリストから選択します。新しい会社の追加は') }} <NuxtLink to="/japan/ports" class="ac">{{ t('Ports & shippers', '港・船会社') }}</NuxtLink>. {{ file.ap_id ? t('A new arrival date tells the dealer.', '到着予定の変更はディーラーに通知されます。') : '' }}</p>
    </section>

    <!-- 6. documents -->
    <section class="pssec">
      <header><h3>6. {{ t('Car documents', '車両書類') }}</h3><span class="chip" :class="st?.docs ? 'ok' : 'warn'">{{ st?.docs ? t('Done', '完了') : t('To do', '未完了') }}</span></header>
      <div v-for="x in DOCS" :key="x.k" v-show="x.k !== 'vvr' || vvrNeeded" class="psdoc">
        <div class="psdoctop"><b>{{ t(x.en, x.ja) }}</b><span class="chip" :class="docsOf(x.k).length ? 'ok' : 'warn'">{{ docsOf(x.k).length ? t('Uploaded', '済') : t('Needed', '必要') }}</span></div>
        <div v-for="d in docsOf(x.k)" :key="d.id" class="psgot"><button type="button" class="psopen" @click="open(d)">✓ {{ short(d.name) }}</button><button type="button" class="psdel" :disabled="busy" :aria-label="t('Remove', '削除') + ' ' + d.name" @click="removeDoc(d)">×</button></div>
        <FileDrop accept="application/pdf,image/*" :disabled="busy" @change="(e: Event) => onDoc(x.k, e)" />
      </div>
      <label class="pschk"><input type="checkbox" :checked="vvrNeeded" :disabled="busy" @change="setVvr(($event.target as HTMLInputElement).checked)" /> {{ t('This car needs the VVR (Japanese maker)', 'この車両はVVRが必要(日本メーカー)') }}</label>
      <p class="muted small">{{ t('Kept in R2 under ' + file.no + ' / documents. The dealer can open them after the deposit is received.', 'R2の ' + file.no + ' / documents に保存されます。手付金入金後、ディーラーが開けます。') }}</p>
    </section>
  </div>
</template>

<script setup lang="ts">
// The work of the "At port" step: everything is saved here, the checklist above follows by itself, and "At port" can be marked only when all is done.
import { isJapanMaker } from '@aim/core'

const props = defineProps<{ file: any; stamp: number }>()
const emit = defineEmits<{ changed: []; status: [s: any] }>()
const db = useDb()
const { t, today: todayFn } = useJp()
const today = todayFn()
const SPARES = [{ k: 'spare_key', en: 'Spare key', ja: 'スペアキー' }, { k: 'gear_knob', en: 'Gear knob', ja: 'シフトノブ' }, { k: 'carpet', en: 'Carpet (floor mats)', ja: 'カーペット(フロアマット)' }, { k: 'manual', en: 'Manual book', ja: '取扱説明書' }]
const DOCS = [
  { k: 'export_cert_en', en: 'Export Certificate (English)', ja: '輸出証明書(英語)' }, { k: 'export_cert_ja', en: 'Export Certificate (Japanese)', ja: '輸出証明書(日本語)' },
  { k: 'reg_record_en', en: 'Certificate of Registration Preserved Record (English)', ja: '登録事項等証明書(英語)' }, { k: 'reg_record_ja', en: 'Certificate of Registration Preserved Record (Japanese)', ja: '登録事項等証明書(日本語)' },
  { k: 'vvr', en: 'Variant/Grade Verification Report (VVR)', ja: 'VVR(型式・グレード確認書)' },
]
const st = ref<any>(null), docs = ref<any[]>([]), lists = ref<any[]>([]), staff = ref<any[]>([])
const busy = ref(false), err = ref(''), progress = ref('')
const msg = reactive<Record<string, string>>({ engine: '', spares: '', dereg: '', vessel: '' })
const urls = reactive<Record<string, string>>({})
const engineNo = ref(''), plate = ref<string>(''), vvrNeeded = ref(false)
const sp = reactive<Record<string, string>>({ spare_key: 'none', gear_knob: 'none', carpet: 'none', manual: 'none' })
const dereg = reactive({ done: false, on: today, by: '' })
const v = reactive<any>({ company: '', port: '', vessel: '', booked_on: '', etd: '', eta: '' })
const vm = reactive({ etd: false, eta: false })      // true: only the month is known
const photos = computed(() => docs.value.filter((d) => d.kind === 'photo'))
const enginePhotos = computed(() => docs.value.filter((d) => d.kind === 'engine_photo'))
const docsOf = (k: string) => docs.value.filter((d) => d.kind === k)
const staffNames = computed(() => { const a = staff.value.map((s: any) => s.name as string); return dereg.by && !a.includes(dereg.by) ? [...a, dereg.by] : a })
const names = (kind: string, cur: string) => { const a = lists.value.filter((x) => x.kind === kind && x.active).map((x) => x.name as string); return cur && !a.includes(cur) ? [...a, cur] : a }
const short = (n: string) => (n.length > 34 ? n.slice(0, 31) + '…' : n)
const flash = (k: string, m: string) => { msg[k] = m; setTimeout(() => { if (msg[k] === m) msg[k] = '' }, 3000) }

async function load() {
  const id = props.file.id
  const [f, s, d, l, p, q] = await Promise.all([
    db.from('car_files').select('engine_no,plate_shaken,spares,dereg_done,dereg_on,dereg_by,vvr_needed,brand').eq('id', id).maybeSingle(), db.from('car_shipments').select('*').eq('file_id', id).maybeSingle(),
    db.from('car_docs').select('*').eq('file_id', id).order('created_at'), db.from('jp_lists').select('kind,name,active').order('name'), db.rpc('port_status', { p_file: id }), db.rpc('japan_people'),
  ])
  if (f.error || p.error) { err.value = /port_status|plate_shaken/.test((f.error || p.error)!.message) ? t('Run database file 136 first.', 'データベース更新136を先に実行してください。') : (f.error || p.error)!.message; return }
  const c: any = f.data || {}
  engineNo.value = c.engine_no || ''; plate.value = c.plate_shaken || ''
  for (const x of SPARES) sp[x.k] = c.spares?.[x.k] || 'none'
  Object.assign(dereg, { done: !!c.dereg_done, on: c.dereg_on || today, by: c.dereg_by || '' })
  if (c.vvr_needed == null) { vvrNeeded.value = isJapanMaker(c.brand); await db.from('car_files').update({ vvr_needed: vvrNeeded.value }).eq('id', id) } else vvrNeeded.value = !!c.vvr_needed
  const sh: any = s.data || {}
  Object.assign(v, { company: sh.company || '', port: sh.port || '', vessel: sh.vessel || '', booked_on: sh.booked_on || '' })
  for (const k of ['etd', 'eta'] as const) { vm[k] = !!sh[k + '_month']; v[k] = !sh[k] ? '' : sh[k + '_month'] ? String(sh[k]).slice(0, 7) : sh[k] }
  docs.value = (d.data as any[]) || []; lists.value = (l.data as any[]) || []; staff.value = ((q.data as any)?.staff as any[]) || []
  st.value = p.data; emit('status', p.data)
  const need = photos.value.map((x) => x.path).filter((x) => !urls[x])
  if (need.length) Object.assign(urls, await carPicUrls(db, need))
}
async function after() { await load(); emit('changed') }
async function run(fn: () => Promise<void>) {
  busy.value = true; err.value = ''
  try { await fn() } catch (e: any) { err.value = e.message || String(e) } finally { busy.value = false }
}

/** Put the file in the car's R2 folder and write it down. Pictures are made smaller first. */
async function addOne(kind: string, f: File, name: string, visible: boolean) {
  if (!['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif', 'image/gif'].includes(f.type)) throw new Error(t('Choose a PDF or a picture (JPG, PNG, WEBP)', 'PDFまたは画像 (JPG・PNG・WEBP) を選んでください'))
  const smaller = f.type.startsWith('image/') && f.type !== 'image/gif'
  const body: Blob = smaller ? await shrinkPhoto(f) : f
  const path = await carFilePut(db, props.file.no, kind, body, smaller ? f.name.replace(/\.[^.]+$/, '') + '.jpg' : f.name)
  const r = await db.rpc('car_doc_add_r2', { p_file: props.file.id, p_kind: kind, p_name: name, p_path: path, p_visible: visible })
  if (r.error) { await carFileDrop(db, path); throw r.error }
}
function pick(ev: Event) { const el = ev.target as HTMLInputElement; const list = [...(el.files || [])]; el.value = ''; return list }
const onPhotos = (ev: Event) => run(async () => {
  const list = pick(ev), failed: string[] = [], before = photos.value.length
  for (const [i, f] of list.entries()) {
    progress.value = t(`Uploading ${i + 1} of ${list.length} ...`, `アップロード中 ${i + 1}/${list.length} ...`)
    try { await addOne('photo', f, `Port photo ${before + i + 1}`, true) } catch (e: any) { failed.push(e.message) }
  }
  progress.value = ''; await after()
  if (failed.length) err.value = failed.join(' · ')
})
const onEngine = (ev: Event) => run(async () => { const f = pick(ev)[0]; if (!f) return; await addOne('engine_photo', f, 'Engine number photo', false); await after() })
const onDoc = (kind: string, ev: Event) => run(async () => { const f = pick(ev)[0]; if (!f) return; await addOne(kind, f, (DOCS.find((x) => x.k === kind)?.en || kind) + ' · ' + f.name, true); await after() })
const removeDoc = (d: any) => run(async () => {
  if (!await askYes(t(`Remove "${d.name}"? The file is deleted.`, `「${d.name}」を削除しますか?ファイルは消去されます。`), { title: t('Remove', '削除'), ok: t('Remove', '削除'), cancel: t('Keep it', 'そのまま'), danger: true })) return
  const r = await db.rpc('car_doc_remove', { p_doc: d.id })
  if (r.error) throw r.error
  await carFileDrop(db, r.data as string); delete urls[d.path]; await after()
})
async function open(d: any) { err.value = ''; try { await openCarFile(db, d.path) } catch (e: any) { err.value = e.message } }

const saveEngine = () => run(async () => { const r = await db.rpc('port_save_engine', { p_file: props.file.id, p_engine_no: engineNo.value }); if (r.error) throw r.error; flash('engine', t('Saved', '保存しました')); await after() })
const saveSpares = () => run(async () => { const r = await db.rpc('port_save_spares', { p_file: props.file.id, p: { ...sp } }); if (r.error) throw r.error; flash('spares', t('Saved', '保存しました')); await after() })
const saveDereg = () => run(async () => {
  if (plate.value === 'have' && dereg.done && (!dereg.on || !dereg.by)) throw new Error(t('Give the date and who did the deregistration', '日付と担当者を入力してください'))
  const r = await db.rpc('port_save_dereg', { p_file: props.file.id, p_plate_shaken: plate.value, p_done: dereg.done, p_on: dereg.done ? dereg.on : null, p_by: dereg.done ? dereg.by : null })
  if (r.error) throw r.error; flash('dereg', t('Saved', '保存しました')); await after()
})
const saveVessel = () => run(async () => {
  const p: Record<string, unknown> = { company: v.company, port: v.port, vessel: v.vessel, booked_on: v.booked_on }
  for (const k of ['etd', 'eta'] as const) { p[k] = v[k] ? (vm[k] ? v[k] + '-01' : v[k]) : null; p[k + '_month'] = vm[k] }
  const r = await db.rpc('port_save_vessel', { p_file: props.file.id, p }); if (r.error) throw r.error
  flash('vessel', t('Saved', '保存しました')); await after()
})
const setVvr = (on: boolean) => run(async () => { const r = await db.from('car_files').update({ vvr_needed: on }).eq('id', props.file.id); if (r.error) throw r.error; vvrNeeded.value = on; await after() })

watch(() => props.stamp, load)
onMounted(load)
</script>

<style scoped>
.ps { display: grid; gap: 12px; margin-top: 4px; min-width: 0; }
.pssec { border: 1px solid var(--line); border-radius: 12px; padding: 12px 14px; background: var(--s1, rgba(255, 255, 255, .03)); display: grid; gap: 10px; min-width: 0; }
.pssec header { display: flex; flex-wrap: wrap; gap: 6px 10px; align-items: center; justify-content: space-between; }
.pssec h3 { margin: 0; font-size: 14px; }
.psgrid { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; align-items: start; } .psgrid .f { margin: 0; }
.psact { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.psphotos { display: grid; grid-template-columns: repeat(auto-fill, minmax(96px, 1fr)); gap: 8px; }
.psphoto { position: relative; aspect-ratio: 4 / 3; border-radius: 8px; overflow: hidden; background: var(--s2); }
.pspic { display: block; width: 100%; height: 100%; padding: 0; border: 0; background: none; cursor: pointer; } .pspic img { width: 100%; height: 100%; object-fit: cover; display: block; }
.psx { position: absolute; top: 4px; right: 4px; width: 26px; height: 26px; border-radius: 50%; border: 0; background: rgba(0, 0, 0, .65); color: #fff; cursor: pointer; }
.psgot { display: flex; gap: 4px; align-items: center; max-width: 100%; margin-bottom: 4px; }
.psopen { background: #12261b; border: 1px solid #245a3b; color: var(--ok); border-radius: 9px; padding: 4px 9px; font-size: 12px; cursor: pointer; text-align: left; overflow-wrap: anywhere; }
.psopen:hover { background: var(--ac); border-color: var(--ac); color: #fff; }
.psdel { background: none; border: 0; color: var(--mu); cursor: pointer; font-size: 16px; padding: 0 4px; } .psdel:hover { color: var(--bad); }
.psspares { display: grid; gap: 8px; }
.psspare { display: grid; grid-template-columns: minmax(120px, 1fr) minmax(170px, 1.3fr); gap: 10px; align-items: center; } .psspare select { width: 100%; }
.psradios { display: flex; flex-wrap: wrap; gap: 8px; }
.psradios label { display: flex; gap: 6px; align-items: center; background: var(--s2); border: 1px solid var(--line); border-radius: 99px; padding: 6px 14px; cursor: pointer; font-size: 13px; }
.psradios label.on { border-color: var(--ac); color: var(--ac); } .psradios input { width: auto; height: auto; accent-color: var(--ac); }
.pschk { display: flex; gap: 8px; align-items: center; font-size: 13px; } .pschk input { width: auto; height: auto; accent-color: var(--ac); }
.psdoc { display: grid; gap: 6px; padding-top: 10px; border-top: 1px solid var(--line); } .psdoc:first-of-type { border-top: 0; padding-top: 0; }
.psdoctop { display: flex; flex-wrap: wrap; gap: 6px 10px; align-items: center; justify-content: space-between; }
@media (max-width: 760px) { .psspare { grid-template-columns: 1fr; gap: 4px; } }
</style>
