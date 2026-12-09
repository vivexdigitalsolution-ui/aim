<template>
  <div style="max-width: 980px">
    <NuxtLink to="/membership" class="ac">‹ All members</NuxtLink>
    <div v-if="err" class="err" style="margin: 12px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="row">
      <h1 style="margin-top: 8px">{{ row.name }}</h1>
      <p class="sub">{{ row.contact }}</p>
      <div v-if="done" class="okmsg" style="margin-bottom: 12px">{{ done }}</div>

      <div class="card row wrap" style="justify-content: space-between; gap: 14px">
        <div>
          <div class="muted small">Plan today</div>
          <div style="font-size: 26px; font-weight: 800">{{ planLabel(row.plan) }}</div>
          <div>{{ row.how }}<template v-if="row.ends"> · ends <b>{{ dayOf(row.ends) }}</b> ({{ row.daysLeft }} {{ row.daysLeft === 1 ? 'day' : 'days' }} left)</template><template v-else-if="row.running"> · no end date</template></div>
        </div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start">
          <button class="btn" @click="giving = true">{{ row.running ? 'Extend or change plan' : 'Give plan' }}</button>
          <button v-if="isAdmin && row.running" class="btn ghost down" @click="open('end')">End plan now</button>
        </div>
      </div>

      <VersionCard :key="stamp" :ap-id="row.id" @changed="overridden" />

      <div class="card" style="margin-top: 14px">
        <h2 style="margin-bottom: 8px">Payments</h2>
        <div style="overflow-x: auto">
          <table class="mtable mlist">
            <thead><tr><th>Received</th><th>Amount</th><th>For</th><th>Paid by · reference</th><th>Recorded by</th><th /></tr></thead>
            <tbody>
              <tr v-for="m in payments" :key="m.id" :class="{ muted: m.cancelled_at }">
                <td data-label="Received"><component :is="m.cancelled_at ? 's' : 'span'">{{ dayPlain(m.received_on) }}</component></td>
                <td data-label="Amount"><component :is="m.cancelled_at ? 's' : 'b'">{{ rm(m.amount) }}</component><div v-if="Number(m.tax_amount) > 0" class="small muted">includes {{ m.tax_name }} {{ rm(m.tax_amount) }}</div></td>
                <td data-label="For">{{ planLabel(m.plan) }} · {{ dayOf(m.period_from) }} to {{ dayOf(m.period_to) }}<span v-if="m.launch_offer" class="chip ac" style="margin-left: 6px">offer</span><div v-if="m.note" class="small muted">{{ m.note }}</div></td>
                <td data-label="Paid by">{{ PAY_METHODS[m.method] || (m.method === 'online' ? 'Online (Billplz)' : m.method) }}<template v-if="m.reference"> · {{ m.reference }}</template></td>
                <td data-label="Recorded by">{{ m.recorded_name }} · {{ dayOf(m.recorded_at) }}<div v-if="m.cancelled_at" class="small">Cancelled by {{ m.cancelled_name }}: {{ m.cancel_reason }}<template v-if="m.refund_amount != null"> · refunded {{ rm(m.refund_amount) }}<template v-if="Number(m.refund_fee) > 0">, gateway fee kept {{ rm(m.refund_fee) }}</template></template></div></td>
                <td class="act"><button v-if="isAdmin && !m.cancelled_at" class="btn ghost sm" @click="open('cancel', m)">Cancel record</button></td>
              </tr>
              <tr v-if="!payments.length"><td colspan="6" class="muted">No payment recorded.</td></tr>
            </tbody>
          </table>
        </div>
        <p class="muted small" style="margin-top: 8px">A payment record is never deleted. A wrong one is cancelled with a reason.</p>
      </div>

      <div class="card" style="margin-top: 14px">
        <h2 style="margin-bottom: 8px">History</h2>
        <ul style="list-style: none; padding: 0; display: grid; gap: 10px">
          <li v-for="e in events" :key="e.id"><b>{{ dayOf(e.at) }}</b> · {{ e.actor_name }}: {{ e.detail }}</li>
          <li v-if="!events.length" class="muted">Nothing yet.</li>
        </ul>
      </div>

      <GivePlan v-if="giving" :ap-id="row.id" :name="row.name" :now="nowText" :start-plan="row.running ? row.plan : recommended" @close="giving = false" @saved="saved" />

      <div v-if="box" class="moverlay" @click.self="!busy && (box = null)">
        <form class="mdialog mform" role="dialog" aria-modal="true" :aria-label="box.kind === 'end' ? 'End plan' : 'Cancel payment record'" @submit.prevent="confirmBox">
          <h2 style="font-size: 20px">{{ box.kind === 'end' ? `End ${planLabel(row.plan)} now` : `Cancel the ${rm(box.payment.amount)} record` }}</h2>
          <p class="muted">{{ box.kind === 'end' ? `${row.name} moves to Free at once. Payment records stay as they are.` : 'The record stays in the list, marked as cancelled. Check what the plan should be now.' }}</p>
          <label>Reason (needed)<input v-model="box.reason" maxlength="200" /></label>
          <template v-if="box.kind === 'cancel'">
            <div class="muted small">The plan today: <b>{{ planLabel(row.plan) }}</b><template v-if="row.ends">, ends {{ dayOf(row.ends) }}</template>. This payment covered {{ dayOf(box.payment.period_from) }} to {{ dayOf(box.payment.period_to) }}.</div>
            <label class="mcheck"><input v-model="box.action" type="radio" value="keep" />Leave the plan as it is</label>
            <label class="mcheck"><input v-model="box.action" type="radio" value="date" />Set a new end date</label>
            <label v-if="box.action === 'date'">New end date<input v-model="box.end" type="date" /></label>
            <label class="mcheck"><input v-model="box.action" type="radio" value="free" />Move to Free now</label>
            <div class="mtwo">
              <label>Money returned to the dealer (RM, if any)<NumInput :model-value="asNum(box.refund)" decimal placeholder="0.00" @update:model-value="box.refund = $event == null ? '' : String($event)" /></label>
              <label>Gateway fee kept (RM, if any)<NumInput :model-value="asNum(box.fee)" decimal placeholder="0.00" @update:model-value="box.fee = $event == null ? '' : String($event)" /></label>
            </div>
            <div class="muted small">Refund rule: in full for a double or wrong charge or a service we could not give; within 7 days of a first purchase with the fee kept; otherwise none. Pay the dealer back by bank transfer first, then write it here.</div>
          </template>
          <div v-if="box.error" class="err" role="alert">{{ box.error }}</div>
          <div class="row" style="gap: 8px">
            <button type="button" class="btn ghost mmain" :disabled="busy" @click="box = null">Keep it</button>
            <button type="submit" class="btn mmain" :disabled="busy || !box.reason.trim() || (box.kind === 'cancel' && (!box.action || (box.action === 'date' && !box.end)))">{{ box.kind === 'end' ? 'End the plan' : 'Cancel the record' }}</button>
          </div>
        </form>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const route = useRoute()
const { isAdmin, planLabel, plans, loadPlans } = useAuth()
const id = route.params.id as string
const loading = ref(true), busy = ref(false), err = ref(''), done = ref('')
const row = ref<MemberRow | null>(null), payments = ref<any[]>([]), events = ref<any[]>([])
const giving = ref(false), box = ref<any>(null), stamp = ref(0)
const recommended = computed(() => plans.value.find((p) => p.recommended)?.id || 'member')
const nowText = computed(() => {
  const r = row.value
  if (!r) return ''
  return !r.running ? 'Free' : `${planLabel(r.plan)} ${r.source === 'trial' ? 'trial' : ''}${r.ends ? ', ends ' + dayOf(r.ends) : ', no end date'}`.replace('  ', ' ')
})

async function load() {
  const [p, s, m, e, set] = await Promise.all([
    db.from('profiles').select('id,company_name,contact_name,email,phone,status,tier,expires_at').eq('id', id).eq('role', 'ap_holder').maybeSingle(),
    db.from('membership_state').select('*').eq('ap_id', id).maybeSingle(),
    db.from('membership_payments').select('*').eq('ap_id', id).order('recorded_at', { ascending: false }).limit(500),
    db.from('membership_events').select('*').eq('ap_id', id).order('at', { ascending: false }).order('id', { ascending: false }).limit(200),
    db.from('membership_settings').select('trial_on').maybeSingle(),
  ])
  const bad = [p, s, m, e, set].find((x) => x.error)
  if (bad) throw bad.error
  if (!p.data) throw new Error('This dealer was not found.')
  payments.value = m.data || []; events.value = e.data || []
  row.value = memberRow(p.data, s.data, payments.value, planLabel, !!(set.data as any)?.trial_on)
}
async function saved() { giving.value = false; done.value = 'Saved.'; await load().catch((e) => { err.value = e.message }); stamp.value++ }
async function overridden(message: string) { done.value = message; await load().catch((e) => { err.value = e.message }) }
function open(kind: 'end' | 'cancel', payment?: any) { done.value = ''; box.value = { kind, payment, reason: '', action: '', end: '', refund: '', fee: '', error: '' } }
async function confirmBox() {
  const b = box.value
  const money = (v: string) => (String(v ?? '').trim() === '' ? null : Number(v))
  if (b.kind === 'cancel' && [b.refund, b.fee].some((v: string) => String(v ?? '').trim() !== '' && !/^\d+(\.\d{1,2})?$/.test(String(v).trim()))) { b.error = 'Write the refund and the fee as numbers, for example 197.50.'; return }
  busy.value = true; b.error = ''
  const { error } = b.kind === 'end'
    ? await db.rpc('membership_end', { p_ap: id, p_reason: b.reason })
    : await db.rpc('membership_cancel_payment', { p_payment: b.payment.id, p_reason: b.reason, p_action: b.action, p_end: b.action === 'date' ? b.end : null, p_refund: money(b.refund), p_fee: money(b.fee) })
  busy.value = false
  if (error) { b.error = error.message; return }
  box.value = null; done.value = 'Saved.'
  await load().catch((e) => { err.value = e.message }); stamp.value++
}
onMounted(async () => {
  try {
    await loadPlans(); await load()
    if (route.query.give) giving.value = true
  } catch (e: any) { err.value = isMissing(e) ? MEMBERSHIP_MISSING : e.message } finally { loading.value = false }
})
</script>
