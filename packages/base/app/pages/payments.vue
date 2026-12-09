<template>
  <div class="om" :class="{ heldpage: held }">
    <NuxtLink v-if="held" to="/pending" class="ac">‹ Back</NuxtLink>
    <h1>My payments</h1>
    <p class="sub">What you owe, what you have paid, and where each car is.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <MoneyWarning />
      <div v-if="held && memberPays.length" class="card" aria-label="Membership payments">
        <h2 style="margin: 0 0 4px">Membership payments</h2>
        <div v-for="(p, i) in memberPays" :key="'m' + i" class="omline"><span>{{ planLabel(p.plan) }} · {{ mday(p.period_from) }} to {{ mday(p.period_to) }}</span><b>RM{{ mmoney(p.amount) }}</b></div>
      </div>
      <div class="card omkv total"><span>Outstanding</span><b>{{ omFmt('JPY', outstanding) }}</b></div>
      <p v-if="!d.orders.length" class="card muted">No invoice yet. When we buy a car for you, the invoice and what to pay show here.</p>
      <div v-for="o in d.orders" :key="o.id" class="card" :aria-label="'Order ' + o.no">
        <div class="omrow" style="justify-content: space-between"><h2 style="margin: 0">{{ o.no }} · {{ o.car }}</h2><span class="chip" :class="o.calc.late_days ? 'bad' : o.status === 'open' ? 'ac' : ''">{{ o.calc.late_days ? o.calc.late_days + ' days late' : o.calc.stage }}</span></div>
        <div class="muted small" style="margin: 6px 0">{{ [o.calc.stage, o.vessel, o.eta ? 'ETA ' + omDay(o.eta) : null, o.bl_no ? 'B/L ' + o.bl_no : null].filter(Boolean).join(' · ') }}</div>
        <div class="omkv total"><span>Invoice {{ o.invoice_no }} total</span><b>{{ omFmt('JPY', o.calc.total) }}</b></div>
        <button type="button" class="btn ghost omb" style="margin: 4px 0 8px" @click="invoice = o">View or print invoice</button>
        <div class="omkv omgood"><span>Paid, confirmed</span><b>{{ omFmt('JPY', o.calc.net) }}</b></div>
        <div v-if="o.calc.deposit_left > 0" class="omkv"><span>Deposit still to pay, due {{ omDay(o.deposit_due) }}</span><b>{{ omFmt('JPY', o.calc.deposit_left) }}</b></div>
        <div class="omkv" :class="{ ombad: o.calc.late_days }"><span>Outstanding<template v-if="o.balance_due">, balance due {{ omDay(o.balance_due) }}</template><template v-else-if="o.calc.outstanding"> · due date set when the ETA is known</template></span><b>{{ omFmt('JPY', o.calc.outstanding) }}</b></div>

        <template v-if="o.status === 'open' && o.calc.outstanding > 0">
          <div class="omline" style="display: block">
            <div class="muted small">Transfer from your ringgit account to our Japan account. We record the yen that arrives.</div>
            <div style="white-space: pre-line; margin: 6px 0">{{ d.account || 'Please ask us for the account details.' }}</div>
            <div>Put this reference: <b style="font-size: 18px">{{ ref_(o) }}</b> <button type="button" class="btn ghost sm omb" @click="copy(ref_(o))">Copy</button></div>
          </div>
          <button v-if="slip?.id !== o.id" type="button" class="btn omb" style="width: 100%" @click="startSlip(o)">Upload payment slip</button>
          <form v-else @submit.prevent="sendSlip">
            <div class="omgrid">
              <label class="f">Yen you sent<OmNum v-model="slip.amount" pre="¥" min="1" required /></label>
              <label class="f">Ringgit you paid (optional)<OmNum v-model="slip.myr" pre="RM" min="0" step="0.01" /></label>
              <label class="f">Day of the transfer<input v-model="slip.day" type="date" :max="d.today" required /></label>
              <label class="f">Slip (PDF or photo)<input type="file" accept="application/pdf,image/*" required @change="slip.file = ($event.target as HTMLInputElement).files?.[0] || null" /></label>
            </div>
            <div v-if="slipErr" class="err" style="margin-bottom: 8px">{{ slipErr }}</div>
            <div class="omrow"><button class="btn omb" :disabled="busy">{{ busy ? 'Sending ...' : 'Send the slip' }}</button><button type="button" class="btn ghost omb" @click="slip = null">Cancel</button></div>
          </form>
          <p class="muted small">A slip shows as waiting until we see the money in our bank.</p>
        </template>

        <div v-for="(p, i) in o.payments" :key="'p' + i" class="omline">
          <span>{{ omWhat[p.kind] }} <b>{{ omFmt('JPY', p.amount) }}</b> · {{ omDay(p.paid_on) }}<br /><span class="chip" :class="omPayState[p.status]?.cls">{{ p.status === 'confirmed' ? 'Confirmed' : p.status === 'void' ? 'Not accepted: ' + p.reason : 'Waiting for us to check' }}</span></span>
          <button v-if="p.status === 'confirmed'" type="button" class="btn ghost sm omb" @click="receipt = { order: o, pay: p }">{{ p.receipt_no }}</button>
        </div>
        <div v-for="f in o.docs" :key="f.path" class="omline"><span>{{ f.name }}</span><button type="button" class="btn ghost sm omb" @click="open(f.path)">Open</button></div>
      </div>
      <button v-if="d.orders.length" type="button" class="btn ghost omb" @click="statement">Download my statement</button>
      <MoneyReceipt v-if="receipt" :order="receipt.order" :pay="receipt.pay" :outstanding="receipt.order.calc.outstanding" @close="receipt = null" />
      <MoneyInvoice v-if="invoice" :order-id="invoice.id" @close="invoice = null" />
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { profile, planLabel } = useAuth()
const { load: loadMember, payments: memberPays, day: mday, money: mmoney } = useMembership()
const held = computed(() => heldDealer(profile.value))
onMounted(() => { if (held.value) loadMember(true) })
const d = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false)
const slip = ref<any>(null), slipErr = ref(''), receipt = ref<any>(null), invoice = ref<any>(null)
const outstanding = computed(() => (d.value?.orders || []).reduce((t: number, o: any) => t + Number(o.calc.outstanding), 0))
const ref_ = (o: any) => o.invoice_no || o.no.replace('-', '')
async function copy(t: string) { try { await navigator.clipboard.writeText(t); msg.value = 'Copied ' + t } catch { msg.value = 'The reference is ' + t } }
const startSlip = (o: any) => { slipErr.value = ''; slip.value = { id: o.id, amount: o.calc.next_amount || o.calc.outstanding, myr: '', day: d.value.today, file: null } }
async function sendSlip() {
  const s = slip.value
  busy.value = true; slipErr.value = ''; msg.value = ''
  try {
    if (!s.file) throw new Error('Attach the payment slip')
    const path = await omUpload(db, profile.value!.id, s.id, s.file)
    const { error } = await db.rpc('money_slip_submit', { p_order: s.id, p_amount: Number(s.amount), p_paid_on: s.day, p_path: path, p_sent_myr: s.myr === '' ? null : Number(s.myr) })
    if (error) throw error
    slip.value = null; msg.value = 'Slip sent. It counts once we see the money.'; await load()
  } catch (e: any) { slipErr.value = e.message } finally { busy.value = false }
}
async function open(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }
function statement() {
  const rows: (string | number)[][] = [['Order', 'Car', 'Item', 'Date', 'Receipt', 'Status', 'Amount (JPY)']]
  for (const o of d.value.orders) {
    rows.push([o.no, o.car, 'Invoice ' + (o.invoice_no || o.no), o.invoiced_on || '', '', 'invoiced', o.calc.total])
    for (const p of o.payments) rows.push([o.no, o.car, omWhat[p.kind] || p.kind, p.paid_on, p.receipt_no || '', p.status, p.kind === 'refund' ? p.amount : -p.amount])
    rows.push([o.no, o.car, 'Outstanding', d.value.today, '', '', o.calc.outstanding])
  }
  omCsv(`statement-${d.value.today}.csv`, rows)
}
async function load() { const { data, error } = await db.rpc('my_money'); if (error) throw error; d.value = data }
onMounted(async () => { try { await load() } catch (e: any) { err.value = omMissing(e) ? 'Payments are not switched on yet.' : e.message } finally { loading.value = false } })
</script>

<style scoped>
.heldpage { width: 100%; max-width: 760px; margin: 0 auto; padding: 16px; align-self: start; }
</style>
