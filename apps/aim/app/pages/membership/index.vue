<template>
  <div>
    <h1>Membership</h1>
    <p class="sub">Dealers from both apps. A plan ends on its end date.</p>
    <nav class="mtabs"><NuxtLink to="/membership" class="on" aria-current="page">Members</NuxtLink><NuxtLink to="/membership/settings">Plan settings</NuxtLink><NuxtLink to="/membership/versions">Versions</NuxtLink></nav>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="!err">
      <div v-if="review.length" class="card" style="border-color: var(--warn); margin-bottom: 14px" aria-label="Online payments to check">
        <h2 style="margin: 0 0 4px">Online payments to check ({{ review.length }})</h2>
        <p class="muted small" style="margin: 0 0 10px">The money may have arrived but the plan was not given. Look in the Billplz dashboard, then use Give plan or refund, and write what you did.</p>
        <div v-for="o in review" :key="o.id" class="rv">
          <div><b>{{ o.dealer_name || 'Dealer' }}</b> · {{ planLabel(o.plan) }} {{ o.period === 'year' ? 'yearly' : 'monthly' }} · {{ rm(o.amount) }} · {{ dayPlain(o.created_at) }}<div class="small muted">Bill {{ o.bill_id }} · {{ o.error }}</div></div>
          <div class="rvact">
            <NuxtLink :to="`/membership/${o.ap_id}?give=1`" class="btn ghost sm gbtn">Give plan</NuxtLink>
            <input v-model="notes[o.id]" :aria-label="'What was done for bill ' + o.bill_id" placeholder="What did you do?" />
            <button type="button" class="btn sm gbtn" :disabled="!(notes[o.id] || '').trim() || busyId === o.id" @click="resolve(o)">Done</button>
          </div>
          <div v-if="rvErr[o.id]" class="err small">{{ rvErr[o.id] }}</div>
        </div>
      </div>
      <div class="mtiles">
        <div class="card"><span class="muted small">Paid now</span><b>{{ rows.filter((r) => r.source === 'paid').length }}</b></div>
        <div class="card"><span class="muted small">On trial</span><b>{{ rows.filter((r) => r.source === 'trial').length }}</b></div>
        <div class="card"><span class="muted small">Ending in 7 days</span><b>{{ rows.filter((r) => r.endingSoon).length }}</b></div>
        <div class="card"><span class="muted small">Received this month</span><b>{{ rmShort(received) }}</b></div>
      </div>
      <div class="row wrap" style="gap: 8px; margin-bottom: 12px">
        <input v-model="search" aria-label="Search dealers" placeholder="Search company, name, email" style="width: 280px; max-width: 100%" />
        <button v-for="f in filters" :key="f.key" type="button" class="chip tag" :class="{ on: filter === f.key }" @click="filter = f.key">{{ f.label }} {{ rows.filter(f.fits).length }}</button>
      </div>
      <div class="card" style="padding: 4px 12px; overflow-x: auto">
        <table class="mtable mlist">
          <thead><tr><th>Dealer</th><th>Plan today</th><th>How</th><th>Ends</th><th>Last payment</th><th /></tr></thead>
          <tbody>
            <tr v-for="r in shown" :key="r.id">
              <td><NuxtLink :to="`/membership/${r.id}`" class="ac"><b>{{ r.name }}</b></NuxtLink><div v-if="r.status !== 'active'" class="small muted">{{ r.status === 'pending' ? 'waiting for approval' : r.status }}</div></td>
              <td data-label="Plan"><span class="mplan" :class="r.plan">{{ planLabel(r.plan) }}</span></td>
              <td data-label="How">{{ r.how }}</td>
              <td data-label="Ends" :class="{ ac: r.endingSoon }">{{ r.ends ? dayOf(r.ends) + (r.endingSoon ? ' · ' + r.daysLeft + (r.daysLeft === 1 ? ' day left' : ' days left') : '') : r.running ? 'No end date' : '—' }}</td>
              <td data-label="Last payment">{{ r.last ? rm(r.last.amount) + ' · ' + dayPlain(r.last.received_on) : '—' }}</td>
              <td class="act"><NuxtLink :to="`/membership/${r.id}?give=1`" class="btn ghost sm gbtn">{{ r.running ? 'Extend' : 'Give plan' }}</NuxtLink></td>
            </tr>
            <tr v-if="!shown.length"><td colspan="6" class="muted">No dealer here.</td></tr>
          </tbody>
        </table>
      </div>
      <p class="muted small" style="margin-top: 12px">Approving a new dealer, bid limits and devices stay in AP holders. A plan is changed only here, so every change has a record.</p>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { planLabel, plans, loadPlans } = useAuth()
const loading = ref(true), err = ref(''), search = ref(''), filter = ref('all')
const rows = ref<MemberRow[]>([]), received = ref(0)
const review = ref<any[]>([]), notes = reactive<Record<string, string>>({}), rvErr = reactive<Record<string, string>>({}), busyId = ref('')
async function loadReview() {
  const { data, error } = await db.from('online_payments').select('*').eq('status', 'review').order('created_at', { ascending: false })
  review.value = error ? [] : data || []                // before update 77 there is no such table: nothing to show
}
async function resolve(o: any) {
  busyId.value = o.id; rvErr[o.id] = ''
  const { error } = await db.rpc('online_mark_done', { p_id: o.id, p_note: (notes[o.id] || '').trim() })
  busyId.value = ''
  if (error) { rvErr[o.id] = error.message; return }
  await loadReview()
}

const filters = computed(() => [
  { key: 'all', label: 'All', fits: () => true },
  { key: 'trial', label: 'Trial', fits: (r: MemberRow) => r.source === 'trial' },
  ...plans.value.map((p) => ({ key: p.id, label: p.name, fits: (r: MemberRow) => r.plan === p.id })),
  { key: 'soon', label: 'Ending soon', fits: (r: MemberRow) => r.endingSoon },
])
const shown = computed(() => {
  const s = search.value.trim().toLowerCase(), f = filters.value.find((x) => x.key === filter.value) || filters.value[0]!
  return rows.value.filter((r) => f.fits(r) && (!s || (r.name + ' ' + r.contact).toLowerCase().includes(s)))
})

/** every row, a thousand at a time */
async function every(build: () => any) {
  const out: any[] = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999)
    if (error) throw error
    out.push(...(data || []))
    if ((data || []).length < 1000) return out
  }
}
onMounted(async () => {
  try {
    await loadPlans()
    const [people, states, pays, settings] = await Promise.all([
      every(() => db.from('profiles').select('id,company_name,contact_name,email,phone,status,tier,expires_at,created_at').eq('role', 'ap_holder').order('created_at', { ascending: false }).order('id')),
      every(() => db.from('membership_state').select('*').order('ap_id')),
      every(() => db.from('membership_payments').select('ap_id,amount,received_on,launch_offer,cancelled_at,recorded_at').order('recorded_at', { ascending: false }).order('id')),
      db.from('membership_settings').select('*').maybeSingle(),
    ])
    if (settings.error) throw settings.error
    await loadReview()
    const byAp = new Map<string, any[]>()
    for (const m of pays) (byAp.get(m.ap_id) || byAp.set(m.ap_id, []).get(m.ap_id)!).push(m)
    const state = new Map(states.map((s: any) => [s.ap_id, s]))
    rows.value = people.map((p) => memberRow(p, state.get(p.id), byAp.get(p.id) || [], planLabel, !!(settings.data as any)?.trial_on))
    const month = todayMyt().slice(0, 7)
    received.value = pays.filter((m) => !m.cancelled_at && String(m.received_on).startsWith(month)).reduce((sum, m) => sum + Number(m.amount), 0)
  } catch (e: any) { err.value = isMissing(e) ? MEMBERSHIP_MISSING : e.message } finally { loading.value = false }
})
</script>
