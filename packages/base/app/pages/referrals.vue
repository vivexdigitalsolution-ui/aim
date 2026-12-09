<template>
  <div class="om">
    <h1>{{ d?.status === 'approved' || d?.status === 'suspended' ? 'My referrals' : 'Become an introducer' }}</h1>
    <p v-if="d" class="sub">Earn {{ commRM(d.fee) }} for each car bought by a new buyer you bring, delivered and paid within {{ d.months }} months. One level only.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <p v-if="d.status === 'pending'" class="card">Your application is with us. Your link works once it is approved.</p>
      <p v-if="d.status === 'suspended'" class="card warnline">Your introducer agreement is suspended<template v-if="d.note">: {{ d.note }}</template>.</p>
      <p v-if="d.status === 'refused'" class="card warnline">Your last application was not approved<template v-if="d.note">: {{ d.note }}</template>. You can send it again.</p>

      <form v-if="!d.status || d.status === 'refused'" class="card" aria-label="Application" novalidate @submit.prevent="apply">
        <h2>Terms</h2>
        <div class="omterms">{{ d.terms }}</div>
        <div class="omgrid" style="margin-top: 14px">
          <label class="f">Full name as in IC<input v-model="f.legal_name" /></label>
          <label class="f">IC number<input v-model="f.ic_no" inputmode="numeric" /></label>
          <label class="f">Photo of your IC (kept private)<input type="file" accept="application/pdf,image/*" @change="file = ($event.target as HTMLInputElement).files?.[0] || null" /></label>
          <label class="f">Bank<input v-model="f.bank_name" /></label>
          <label class="f">Account number, in your own name<input v-model="f.bank_account" inputmode="numeric" /></label>
        </div>
        <label class="omrow small omtick"><input v-model="f.accept" type="checkbox" /> I accept these terms. I never collect money from a buyer.</label>
        <label class="omrow small omtick"><input v-model="f.adult" type="checkbox" /> I am a Malaysian aged 18 or above.</label>
        <div v-if="fErr" class="err" style="margin: 8px 0">{{ fErr }}</div>
        <button class="btn omb" :disabled="busy">{{ busy ? 'Sending ...' : 'Send application' }}</button>
      </form>

      <template v-if="d.status === 'approved' || d.status === 'suspended'">
        <div v-if="d.code" class="card" aria-label="Your link">
          <div class="muted small">Your link</div>
          <b style="overflow-wrap: anywhere">{{ link }}</b>
          <div class="muted small" style="margin: 8px 0">Backup code <b style="font-size: 18px">{{ d.code }}</b></div>
          <div class="omrow"><a class="btn omb" :href="share" target="_blank" rel="noopener">Share on WhatsApp</a><button type="button" class="btn ghost omb" @click="copy">Copy link</button></div>
        </div>
        <div class="omtiles">
          <div class="omtile"><b>{{ commRM(sum(['waiting'])) }}</b><span>not earned yet</span></div>
          <div class="omtile" data-tone="warn"><b>{{ commRM(sum(['earned', 'approved'])) }}</b><span>earned, to be paid</span></div>
          <div class="omtile"><b>{{ commRM(sum(['paid', 'taken back'])) }}</b><span>paid to you</span></div>
        </div>
        <div class="card" aria-label="My buyers">
          <h2>My buyers</h2>
          <p v-if="!d.buyers.length" class="muted small">No buyer yet.<template v-if="d.waiting"> {{ d.waiting }} waiting to confirm.</template></p>
          <div v-for="(b, i) in d.buyers" :key="i" class="omline">
            <span><b>{{ b.name }}</b><br /><span class="muted small">{{ b.over ? 'period ended ' + omDay(b.until) : 'counts until ' + omDay(b.until) }}<template v-if="b.cars > 1"> · {{ b.cars }} cars</template></span></span>
            <span class="chip" :class="b.over ? '' : 'ac'">{{ b.over ? 'No more commission' : b.stage }}</span>
          </div>
          <p class="muted small" style="margin-top: 10px">Names are hidden to protect buyers. Buyers pay the company only.</p>
        </div>
        <div v-if="mine.length" class="card" aria-label="My referral commission">
          <h2>My referral commission</h2>
          <div v-for="(l, i) in mine" :key="i" class="omline"><span>{{ l.car }}<br /><span class="muted small"><template v-if="l.earned_on">earned {{ omDay(l.earned_on) }}</template><template v-if="l.paid_on"> · paid {{ omDay(l.paid_on) }}</template></span></span>
            <span class="omrow"><span class="chip" :class="commState[l.state]?.cls">{{ l.state === 'earned' ? 'Waiting for approval' : commState[l.state]?.label }}</span><b>{{ commRM(l.amount) }}</b></span></div>
        </div>
        <details class="card omdet"><summary>The terms you accepted</summary><div class="omterms">{{ d.terms }}</div></details>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { profile } = useAuth()
const d = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false), fErr = ref('')
const f = reactive({ legal_name: '', ic_no: '', bank_name: '', bank_account: '', accept: false, adult: false }), file = ref<File | null>(null)
const mine = ref<any[]>([])
const link = computed(() => (import.meta.client && d.value?.code ? `${outsiderUrl()}/r/${d.value.code}` : ''))
const share = computed(() => 'https://wa.me/?text=' + encodeURIComponent(`Looking for a car from Japan? ${link.value} (I may receive a commission; it does not change your price.)`))
const sum = (states: string[]) => mine.value.filter((l) => states.includes(l.state)).reduce((t, l) => t + Number(l.amount), 0)
async function copy() { try { await navigator.clipboard.writeText(link.value); msg.value = 'Link copied' } catch { msg.value = 'Your link: ' + link.value } }
async function load() {
  const { data, error } = await db.rpc('intro_me')
  if (error) throw error
  d.value = data
  if (!f.legal_name) f.legal_name = d.value.name || ''
  const c = await db.rpc('comm_mine')
  mine.value = ((c.data as any)?.lines || []).filter((l: any) => l.kind === 'referral')
}
async function apply() {
  fErr.value = ''; msg.value = ''
  if (!f.legal_name.trim() || !f.ic_no.trim() || !f.bank_name.trim() || !f.bank_account.trim()) { fErr.value = 'Fill in your name, IC number, bank and account number'; return }
  if (!file.value) { fErr.value = 'Attach a photo of your IC'; return }
  if (!f.accept || !f.adult) { fErr.value = 'Tick both boxes'; return }
  if (file.value.size > 10 * 1024 * 1024) { fErr.value = 'The file is larger than 10 MB'; return }
  busy.value = true
  try {
    const path = `${profile.value!.id}/${Date.now()}-${file.value.name.replace(/[^A-Za-z0-9._-]+/g, '_').slice(-60)}`
    const up = await db.storage.from('introducer-ids').upload(path, file.value, { contentType: file.value.type })
    if (up.error) throw up.error
    const { error } = await db.rpc('intro_apply', { p: { ...f, ic_path: path } })
    if (error) throw error
    msg.value = 'Application sent'; await load(); window.scrollTo?.(0, 0)
  } catch (e: any) { fErr.value = e.message } finally { busy.value = false }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = commMissing(e) ? 'The introducer programme is not switched on yet.' : e.message } finally { loading.value = false } })
</script>
