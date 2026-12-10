<template>
  <div class="card" :aria-label="t('Shipment', '船積み')">
    <h2>{{ t('Shipment', '船積み') }}</h2>
    <div v-if="err" class="err" role="alert">{{ err }}</div>
    <div class="grid2">
      <label class="f">{{ t('Shipping company', '船会社・フォワーダー') }}
        <select v-if="lists" v-model="s.company"><option value="">—</option><option v-for="n in names('company', s.company)" :key="n" :value="n">{{ n }}</option></select>
        <input v-else v-model="s.company" />
      </label>
      <label class="f">{{ t('Port of loading', '積出港') }}
        <select v-if="lists" v-model="s.port"><option value="">—</option><option v-for="n in names('port', s.port)" :key="n" :value="n">{{ n }}</option></select>
        <input v-else v-model="s.port" />
      </label>
      <label class="f">{{ t('Vessel', '船名') }}<input v-model="s.vessel" /></label>
      <label class="f">{{ t('B/L number', 'B/L番号') }}<input v-model="s.bl_no" /></label>
      <div v-for="k in DATES" :key="k.k" class="when">
        <label class="f">{{ t(k.en, k.ja) }}
          <input v-if="s[k.k + '_mode'] !== 'tbc'" :key="s[k.k + '_mode']" v-model="s[k.k]" :type="s[k.k + '_mode'] === 'month' ? 'month' : 'date'" />
          <input v-else :value="t('Not known yet', '未定')" disabled />
        </label>
        <select v-model="s[k.k + '_mode']" :aria-label="k.k.toUpperCase() + ' ' + t('precision', '精度')" @change="s[k.k] = ''">
          <option value="date">{{ t('Exact date', '日付') }}</option><option value="month">{{ t('Month only', '月のみ') }}</option><option value="tbc">{{ t('Not known yet', '未定') }}</option>
        </select>
      </div>
    </div>
    <p v-if="lists" class="muted small" style="margin-top: 8px">{{ t('Company and port are chosen from the lists. A new one is added first under', '会社と港はリストから選択します。新規追加は') }} <NuxtLink to="/japan/ports" class="ac">{{ t('Ports & shippers', '港・船会社') }}</NuxtLink>.</p>
    <p class="muted small" style="margin-top: 8px">{{ file.ap_id ? t('A new arrival date tells the dealer. An exact date also sets the balance due date on the invoice.', '到着予定を変更するとディーラーに通知します。日付指定の場合は残金期限も更新します。') : t('An exact arrival date sets the balance due date on the invoice.', '到着予定日を指定すると残金期限を更新します。') }}</p>
    <div class="row wrap act"><button type="button" class="btn sm" :disabled="busy" @click="save">{{ t('Save shipment', '船積み情報を保存') }}</button><span v-if="msg" class="okmsg">{{ msg }}</span></div>

    <h3>{{ t('Original documents to the dealer', '書類原本の送付') }}</h3>
    <p v-if="sent" class="small"><span class="chip ok">{{ t('Sent', '発送済み') }} {{ saved.originals_sent_on }}</span> {{ saved.courier }} · {{ saved.tracking_no }}</p>
    <p v-if="!paidOk" class="small"><span class="chip warn">{{ t('Keep them', '保管') }}</span> {{ t('The full invoice amount is not yet received and confirmed.', '請求金額の全額入金がまだ確認されていません。') }}</p>
    <template v-else>
      <div class="grid2">
        <label class="f">{{ t('Courier', '配送業者') }}<select v-model="o.courier"><option value="DHL">DHL</option><option value="EMS">EMS</option><option value="Other">{{ t('Other', 'その他') }}</option></select></label>
        <label class="f">{{ t('Tracking number', '追跡番号') }}<input v-model="o.tracking" /></label>
        <label class="f">{{ t('Date sent', '発送日') }}<input v-model="o.day" type="date" :max="jpDay" /></label>
      </div>
      <p class="muted small" style="margin-top: 6px">{{ file.ap_id ? t('The dealer is told, with the tracking number.', 'ディーラーに追跡番号を通知します。') : t('No dealer account is linked: tell the dealer yourself.', 'ディーラーアカウント未連携のため、直接ご連絡ください。') }}</p>
      <div class="row wrap act">
        <button type="button" class="btn sm" :disabled="busy || !o.tracking.trim() || !o.day" @click="send">{{ sent ? t('Correct the sending', '発送情報を修正') : t('Mark originals sent', '原本を発送済みにする') }}</button>
      </div>
    </template>
    <div v-if="sent" class="row wrap act"><button type="button" class="btn ghost sm" :disabled="busy" @click="unsend">{{ t('Not sent after all', '発送を取り消す') }}</button></div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ file: any; stamp: number }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t } = useJp()
const DATES = [{ k: 'etd', en: 'Expected shipment (ETD)', ja: '出港予定 (ETD)' }, { k: 'eta', en: 'Expected arrival (ETA)', ja: '到着予定 (ETA)' }]
const s = reactive<any>({ company: '', port: '', vessel: '', bl_no: '', etd: '', eta: '', etd_mode: 'tbc', eta_mode: 'tbc' })
const o = reactive({ courier: 'DHL', tracking: '', day: '' })
const saved = ref<any>({}), paidOk = ref(false), busy = ref(false), err = ref(''), msg = ref('')
const lists = ref<any[] | null>(null)      // null until database file 98 is run: then the two are typed as before
/** What can be chosen: the active names, and what is already saved on this car even if it was hidden since. */
const names = (kind: string, current: string) => { const a = (lists.value || []).filter((x) => x.kind === kind && x.active).map((x) => x.name); return current && !a.includes(current) ? [...a, current] : a }
const sent = computed(() => !!saved.value.originals_sent_on)
const jpDay = new Date(Date.now() + 9 * 3_600_000).toISOString().slice(0, 10)
async function load(keepForm = false) {
  const [r, m, l] = await Promise.all([db.from('car_shipments').select('*').eq('file_id', props.file.id).maybeSingle(), db.rpc('jp_file_money', { p_file: props.file.id }), db.from('jp_lists').select('kind,name,active').order('name')])
  lists.value = l.error ? null : (l.data || [])
  if (r.error || m.error) { err.value = /car_shipments|jp_file_money/.test((r.error || m.error)!.message) ? t('Run database file 96 first.', 'データベース更新96を先に実行してください。') : (r.error || m.error)!.message; return }
  const d: any = r.data || {}
  saved.value = d; paidOk.value = !!(m.data as any)?.paid_ok
  if (keepForm) return
  Object.assign(s, { company: d.company || '', port: d.port || '', vessel: d.vessel || '', bl_no: d.bl_no || '' })
  for (const k of ['etd', 'eta']) { s[k + '_mode'] = !d[k] ? 'tbc' : d[k + '_month'] ? 'month' : 'date'; s[k] = !d[k] ? '' : d[k + '_month'] ? d[k].slice(0, 7) : d[k] }
  Object.assign(o, { courier: d.courier || 'DHL', tracking: d.tracking_no || '', day: d.originals_sent_on || jpDay })
}
async function save() {
  msg.value = ''; err.value = ''
  for (const k of DATES) if (s[k.k + '_mode'] !== 'tbc' && !s[k.k]) { err.value = t(`Type the ${k.k.toUpperCase()}, or choose "Not known yet"`, `${k.k.toUpperCase()}を入力するか「未定」を選んでください`); return }
  const p: Record<string, unknown> = { company: s.company, port: s.port, vessel: s.vessel, bl_no: s.bl_no }
  for (const k of ['etd', 'eta']) { const m = s[k + '_mode']; p[k] = m === 'tbc' ? null : m === 'month' ? s[k] + '-01' : s[k]; p[k + '_month'] = m === 'month' }
  busy.value = true
  const { error } = await db.rpc('jp_ship_save', { p_file: props.file.id, p })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(); msg.value = t('Saved', '保存しました'); emit('changed')
}
async function originals(courier: string | null, tracking: string | null, day: string | null) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc('jp_originals_save', { p_file: props.file.id, p_courier: courier, p_tracking: tracking, p_day: day })
  busy.value = false
  if (error) { err.value = error.message; return }
  await load(true); emit('changed')
}
async function send() {
  if (!sent.value && !await askYes(t(`Original documents sent by ${o.courier}, tracking ${o.tracking.trim()}?`, `${o.courier}で原本を発送しました(追跡番号 ${o.tracking.trim()})。登録しますか?`), { title: t('Originals sent', '原本発送'), ok: t('Yes, sent', '発送済み'), cancel: t('Not yet', 'まだ') })) return
  await originals(o.courier, o.tracking.trim(), o.day)
}
async function unsend() {
  if (!await askYes(t('Remove the sending and the "Documents sent" step?', '発送記録と「書類送付」の進捗を削除しますか?'), { title: t('Not sent', '発送取り消し'), ok: t('Remove', '削除'), cancel: t('Keep it', 'そのまま'), danger: true })) return
  await originals(null, null, null)
  Object.assign(o, { courier: 'DHL', tracking: '', day: jpDay })
}
watch(() => props.stamp, () => load(true))
onMounted(() => load())
</script>

<style scoped>
h3 { font-size: 13.5px; margin: 18px 0 6px; }
.when { display: grid; gap: 6px; align-content: start; min-width: 0; } .when .f { margin-bottom: 0; }
</style>
