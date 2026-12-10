<template>
  <div class="om">
    <div class="omhead">
      <div><h1>Commission payouts</h1><p class="sub">Approve what has been earned, then record the bank payment. Only admins see this page.</p></div>
      <NuxtLink to="/commission/setup" class="btn ghost omb">Commission setup</NuxtLink>
    </div>
    <div class="omrow" style="margin-bottom: 12px">
      <label class="omrow small">Show <select v-model="month" aria-label="Month"><option value="">everything not yet paid</option><option v-for="m in months" :key="m[0]" :value="m[0]">earned in {{ m[1] }}</option></select></label>
      <button type="button" class="btn ghost omb" :disabled="!lines.length" @click="csv">Download list</button>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="data">
      <div class="omtiles">
        <div class="omtile" data-tone="warn"><b>{{ commRM(sum('earned')) }}</b><span>to approve</span></div>
        <div class="omtile"><b>{{ commRM(sum('approved')) }}</b><span>approved, to pay</span></div>
        <div class="omtile" data-tone="bad"><b>{{ commRM(sum('to take back')) }}</b><span>to take back</span></div>
        <div class="omtile"><b>{{ commRM(sum('paid')) }}</b><span>paid{{ month ? ' (of this month)' : '' }}</span></div>
      </div>
      <p v-if="!lines.length" class="card muted">Nothing here.</p>
      <div v-for="p in people" :key="p.id || 'none'" class="card" :aria-label="p.name">
        <div class="omrow" style="justify-content: space-between">
          <h2 style="margin: 0">{{ p.name }}</h2>
          <span class="omrow">
            <button v-if="p.earned.length" type="button" class="btn omb" :disabled="busy" @click="approve(p)">Approve {{ commRM(total(p.earned)) }}</button>
            <button v-if="p.approved.length" type="button" class="btn omb" :disabled="busy" @click="startPay(p)">Record payment</button>
          </span>
        </div>
        <p v-if="!p.id" class="muted small">Earned, but nobody is chosen. Open the order and choose who gets it.</p>
        <div v-for="l in p.lines" :key="l.id" class="omline">
          <span><NuxtLink :to="`/money/${l.order_id}`" class="ac"><b>{{ l.order_no }}</b></NuxtLink> {{ l.role }} · <span class="muted">{{ l.car }}</span><br />
            <span class="chip" :class="commState[l.state]?.cls">{{ commState[l.state]?.label }}</span>
            <span class="muted small"> earned {{ omDay(l.earned_on) }}<template v-if="l.paid_on"> · paid {{ omDay(l.paid_on) }}, ref {{ l.bank_ref }}</template><template v-if="l.approved_name"> · approved by {{ l.approved_name }}</template></span>
            <span v-if="l.self" class="chip bad">Approved their own</span><span v-if="l.also_closer" class="chip warn">Also the introducer</span></span>
          <span class="omrow"><b>{{ commRM(l.amount) }}</b><button v-if="l.state === 'approved'" type="button" class="btn ghost sm omb" :disabled="busy" @click="unapprove(l)">Undo approval</button></span>
        </div>
        <form v-if="pf && pf.id === p.id" class="omline" style="display: block" @submit.prevent="pay(p)">
          <b>Pay {{ p.name }}: {{ commRM(payNow(p)) }}</b>
          <p v-if="takeBack(p)" class="muted small">{{ commRM(total(p.approved)) }} approved, less {{ commRM(takeBack(p)) }} paid earlier on cancelled orders.</p>
          <div class="omgrid" style="margin-top: 10px">
            <label class="f">Day the money was sent<input v-model="pf.paid_on" type="date" :max="data.today" required /></label>
            <label class="f">Bank reference<input v-model="pf.ref" required /></label>
          </div>
          <div v-if="pfErr" class="err" style="margin-bottom: 8px">{{ pfErr }}</div>
          <div class="omrow"><button class="btn omb" :disabled="busy">Save payment</button><button type="button" class="btn ghost omb" @click="pf = null">Cancel</button></div>
        </form>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const data = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false), month = ref('')
const pf = ref<any>(null), pfErr = ref('')
const months = Array.from({ length: 12 }, (_, i) => { const d = new Date(Date.UTC(new Date().getFullYear(), new Date().getMonth() - i, 1)); return [d.toISOString().slice(0, 7), d.toLocaleDateString('en-GB', { month: 'long', year: 'numeric', timeZone: 'UTC' })] as const })
const lines = computed<any[]>(() => data.value?.lines || [])
const total = (a: any[]) => a.reduce((t, l) => t + Number(l.amount), 0)
const sum = (state: string) => total(lines.value.filter((l) => l.state === state || (state === 'earned' && l.state === 'no person')))
const people = computed(() => {
  const m = new Map<string, any>()
  for (const l of lines.value) {
    const k = l.person_id || ''
    const p = m.get(k) || m.set(k, { id: l.person_id, name: l.person || 'Nobody chosen', lines: [] }).get(k)!
    p.lines.push(l)
  }
  return [...m.values()].map((p) => ({ ...p, earned: p.lines.filter((l: any) => l.state === 'earned'), approved: p.lines.filter((l: any) => l.state === 'approved'), back: p.lines.filter((l: any) => l.state === 'to take back') })).sort((a, b) => a.name.localeCompare(b.name))
})
// whole cancelled lines come off, oldest first, as far as the payment covers them (the database does the same)
const takeBack = (p: any) => { const all = total(p.approved); let back = 0; for (const l of p.back) if (back + Number(l.amount) <= all) back += Number(l.amount); return back }
const payNow = (p: any) => total(p.approved) - takeBack(p)

async function load() {
  const { data: d, error } = await db.rpc('comm_list', { p_month: month.value || null })
  if (error) throw error
  data.value = d
}
async function run(fn: string, args: Record<string, unknown>, done: string) {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  if (error) { err.value = error.message; return false }
  msg.value = done; await load().catch((e) => { err.value = e.message }); return true
}
const approve = async (p: any) => { if (await askYes(`Approve ${commRM(total(p.earned))} for ${p.name}?`, { title: 'Approve commission', ok: 'Approve' })) await run('comm_approve', { p_lines: p.earned.map((l: any) => l.id) }, 'Approved') }
const unapprove = (l: any) => run('comm_unapprove', { p_line: l.id }, 'Approval taken back')
const startPay = (p: any) => { pfErr.value = ''; pf.value = { id: p.id, paid_on: data.value.today, ref: '' } }
async function pay(p: any) {
  busy.value = true; pfErr.value = ''; msg.value = ''
  const { error } = await db.rpc('comm_pay', { p_person: p.id, p_lines: p.approved.map((l: any) => l.id), p_paid_on: pf.value.paid_on, p_ref: pf.value.ref })
  busy.value = false
  if (error) { pfErr.value = error.message; return }
  pf.value = null; msg.value = 'Payment saved'; await load().catch((e) => { err.value = e.message })
}
function csv() {
  omCsv(`commission-${month.value || 'unpaid'}.csv`, [['Person', 'Role', 'Order', 'Car', 'Earned on', 'State', 'Amount (RM)', 'Paid on', 'Bank reference'],
    ...lines.value.map((l) => [l.person || '', l.role, l.order_no, l.car, l.earned_on || '', commState[l.state]?.label || l.state, l.amount, l.paid_on || '', l.bank_ref || ''])])
}
watch(month, () => { pf.value = null; load().catch((e) => { err.value = e.message }) })
onMounted(async () => { try { await load() } catch (e: any) { err.value = /Only an admin/.test(e.message) ? 'Only an admin can open this page. Your own commission is under My commission.' : commMissing(e) ? 'Commission is not set up yet: run supabase/migrations/83_commission.sql in the Supabase SQL Editor.' : e.message } finally { loading.value = false } })
</script>
