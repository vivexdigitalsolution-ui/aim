<template>
  <div class="card" :aria-label="t('Dealer account', 'ディーラーアカウント')">
    <h2>{{ t('Dealer account', 'ディーラーアカウント') }}</h2>
    <div v-if="err" class="err" role="alert">{{ err }}</div>
    <div v-if="msg" class="okmsg">{{ msg }}</div>
    <template v-if="file.ap_id">
      <p class="small" style="margin: 6px 0">{{ t('Linked. The dealer sees this car: order steps and their notes, shipment, ticked documents and port photos.', '連携済み。ディーラーはこの車両の進捗とメモ、船積み情報、公開した書類・写真を閲覧できます。') }} <b>{{ who }}</b></p>
      <button type="button" class="btn ghost sm" :disabled="busy" @click="unlink">{{ t('Unlink', '連携解除') }}</button>
    </template>
    <template v-else>
      <p class="muted small" style="margin: 4px 0 8px">{{ t('Not linked: the dealer cannot see this car. Type their email. If they have no account, an invitation is sent.', '未連携:ディーラーはこの車両を閲覧できません。メールアドレスを入力してください。アカウントがなければ招待を送ります。') }}</p>
      <form @submit.prevent="link">
        <div class="grid2">
          <label class="f">{{ t('Dealer email', 'ディーラーのメール') }}<input v-model="email" type="email" required /></label>
          <label class="f">{{ t('App, if invited', '招待先アプリ') }}<select v-model="version"><option value="aim">AIM</option><option value="partner">PAW-J Partner</option></select></label>
        </div>
        <div class="row wrap act"><button class="btn sm" :disabled="busy || !email.trim()">{{ busy ? t('Working ...', '処理中 ...') : t('Link or invite', '連携・招待') }}</button></div>
      </form>
    </template>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ file: any; people: any[] }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t } = useJp()
const email = ref(''), version = ref('aim'), busy = ref(false), err = ref(''), msg = ref('')
const who = computed(() => props.people.find((p) => p.ap_id === props.file.ap_id)?.name || props.file.party_name || '')
async function rpcLink(p: string | null) {
  const r = await db.rpc('jp_link_dealer', { p_file: props.file.id, p_email: p })
  if (r.error) throw r.error
  return r.data as string | null
}
async function link() {
  const to = email.value.trim().toLowerCase()
  err.value = ''; msg.value = ''
  if (!await askYes(t(`Let ${to} see this car (${props.file.party_name})? Check the address: they will see its steps, shipment, documents and photos.`, `${to} にこの車両(${props.file.party_name})を公開しますか?進捗・船積み・書類・写真が閲覧できます。アドレスを確認してください。`), { title: t('Link or invite', '連携・招待'), ok: t('Yes, link', '連携する'), cancel: t('Go back', '戻る') })) return
  busy.value = true
  try {
    let invited = false
    if (!await rpcLink(to)) {
      const { data, error } = await db.functions.invoke('create-user', { body: { email: to, role: 'ap_holder', company_name: props.file.party_name, phone: props.file.party_phone, app_version: version.value, redirect_to: outsiderUrl(version.value) + '/reset' } })
      if (error || (data as any)?.error) throw new Error((data as any)?.error || (await (error as any)?.context?.json?.().catch(() => null))?.error || (error as any).message)
      if (!await rpcLink(to)) throw new Error(t('The invitation went out, but the account was not found to link. Press the button again in a moment.', '招待は送信されましたが、アカウントが見つかりません。少し待ってもう一度押してください。'))
      invited = true
    }
    email.value = ''; msg.value = invited ? t('Invitation sent and the car linked.', '招待を送り、車両を連携しました。') : t('Linked to their account.', '既存アカウントに連携しました。')
    emit('changed')
  } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
async function unlink() {
  if (!await askYes(t('Unlink this dealer account? They stop seeing the car.', '連携を解除しますか?ディーラーは閲覧できなくなります。'), { title: t('Unlink', '連携解除'), ok: t('Unlink', '解除'), cancel: t('Keep it', 'そのまま'), danger: true })) return
  busy.value = true; err.value = ''; msg.value = ''
  try { await rpcLink(null); emit('changed') } catch (e: any) { err.value = e.message } finally { busy.value = false }
}
</script>
