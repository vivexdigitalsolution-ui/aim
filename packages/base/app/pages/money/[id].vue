<template>
  <div class="om">
    <BackLink :to="hub ? '/sales-orders' : '/money'">{{ hub ? 'Sales orders' : 'Orders &amp; money' }}</BackLink>
    <div v-if="err" class="err" style="margin: 10px 0">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="o">
      <h1 style="margin-top: 8px">{{ o.no }} · {{ o.party_name }}</h1>
      <p class="sub">{{ o.car }} · {{ isStock ? 'Company stock, not sold yet' : isDealer ? 'Dealer order (JPY)' : (o.is_stock ? 'Company stock sold to an end user (RM), ' : 'Customer order (RM), ') + (o.pay_type === 'loan' ? 'bank loan' : 'cash') }}</p>
      <div class="omsteps">
        <span class="chip" :class="c.late_days ? 'bad' : o.status === 'open' ? 'ac' : ''">{{ c.stage }}</span>
        <span v-if="c.late_days" class="chip bad">{{ c.late_days }} days late</span>
        <span v-if="c.refund_due > 0" class="chip bad">Refund due {{ money(c.refund_due) }}</span>
        <span v-if="o.closed_reason" class="chip">{{ o.closed_reason }}</span>
      </div>
      <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>

      <div class="omcols">
        <div style="min-width: 0">
          <form v-if="isStock && o.status === 'open'" class="card" aria-label="Sell to an end user" @submit.prevent="sell">
            <h2>Sell to an end user</h2>
            <p class="muted small">The order then collects money like any customer order. The company roles on it stay as they are; sales and referral are added.</p>
            <div class="omgrid">
              <label class="f">Buyer's name<input v-model="sf.party_name" required /></label>
              <label class="f">Phone (WhatsApp)<input v-model="sf.party_phone" inputmode="tel" /></label>
              <label class="f">Payment<select v-model="sf.pay_type"><option value="cash">Cash</option><option value="loan">Bank loan</option></select></label>
              <label class="f">Car body price<OmNum v-model="sf.body_price" pre="RM" min="0" step="0.01" required /></label>
              <label class="f">Discount given<OmNum v-model="sf.discount" pre="RM" min="0" step="0.01" /></label>
              <label class="f">On-the-road price<OmNum v-model="sf.total_price" pre="RM" min="0" step="0.01" required /></label>
              <label class="f">Deposit (RM, empty = the usual)<OmNum v-model="sf.dep_value" pre="RM" min="0" step="0.01" /></label>
            </div>
            <button class="btn omb" :disabled="busy">Sell to this buyer</button>
          </form>

          <div v-if="!isStock" class="card" aria-label="Money">
            <h2>{{ isDealer ? 'Invoice (JPY)' : 'Money (RM)' }}</h2>
            <template v-if="isDealer">
              <div v-if="editLines" class="omlines">
                <input v-model="lines[0].label" aria-label="Invoice line title" placeholder="Title" />
                <OmNum v-model="lines[0].amount" aria-label="Invoice amount in yen" pre="¥" />
              </div>
              <div v-if="editLines" class="omrow omlinebtns">
                <button type="button" class="btn omb" :disabled="busy || !(Number(lines[0].amount) > 0) || !String(lines[0].label).trim()" @click="saveLines">Save the invoice</button>
                <button type="button" class="btn ghost omb" @click="editLines = false">Cancel</button>
              </div>
              <template v-else>
                <div class="omkv total" style="border-top: 0"><span>{{ lineLabel(d.charges[0]?.label, 0) }}</span><b>{{ money(c.total) }}</b></div>
                <button v-if="o.status === 'open' && (!o.invoiced_on || isAdmin)" type="button" class="btn omb omchange" @click="startLines">Change the amount</button>
                <p class="muted small" style="margin: -8px 0 12px">One amount, all charges included. Changing it also changes the amount on the car file in Car progress.</p>
              </template>
            </template>
            <div v-else class="omkv total"><span>On-the-road price</span><b>{{ money(c.total) }}</b></div>
            <template v-if="split">
              <div class="omkv"><span>{{ split.full ? 'Payment 100%' : 'Deposit ' + split.pct + '%' }}<template v-if="o.deposit_due">, due {{ omDay(o.deposit_due) }}</template></span><b :class="split.depLate ? 'ombad' : split.depLeft <= 0 ? 'omgood' : ''">{{ money(split.depAmt) }}</b></div>
              <div v-if="!split.full" class="omkv"><span>Balance {{ 100 - split.pct }}%<template v-if="o.balance_due">, due {{ omDay(o.balance_due) }}</template><template v-else> (due date comes with the ETA)</template></span><b :class="split.balLate ? 'ombad' : split.balLeft <= 0 ? 'omgood' : ''">{{ money(split.balAmt) }}</b></div>
            </template>
            <div class="omkv omgood"><span>Confirmed received<template v-if="c.refunded > 0"> (after refunds)</template></span><b>{{ money(c.net) }}</b></div>
            <template v-if="!split">
              <div v-if="c.deposit > 0" class="omkv"><span>Deposit<template v-if="o.dep_mode === 'percent'"> ({{ o.dep_value }}% of the body price)</template><template v-if="o.deposit_due">, due {{ omDay(o.deposit_due) }}</template></span><b>{{ money(c.deposit) }}<template v-if="c.deposit_left > 0"> · {{ money(c.deposit_left) }} to go</template></b></div>
            </template>
            <div class="omkv total"><span>Outstanding</span><b :class="{ ombad: c.late_days }">{{ money(c.outstanding) }}</b></div>
            <div v-if="remind" class="omrow" style="margin-top: 6px">
              <a :href="remind" target="_blank" rel="noopener" class="btn ghost omb">Remind on WhatsApp</a>
            </div>
          </div>

          <MoneyInvDetails v-if="isDealer && d.invoice" :order="o" :info="d.invoice" :is-admin="isAdmin" :busy="busy" :file-id="carFileId" :hub="hub" @save="saveInv" @changed="load" @dirty="(v: boolean) => (invDirty = v)">
            <template #actions>
              <template v-if="o.invoiced_on">
                <button type="button" class="btn ghost omb" @click="showInv = true">Print invoice</button>
                <button v-if="isAdmin && o.status === 'open'" type="button" class="btn ghost omb" @click="startRedate">Change dates</button>
                <a v-if="shareLink" :href="shareLink" target="_blank" rel="noopener" class="btn ghost omb">WhatsApp PDF</a>
              </template>
            </template>
          </MoneyInvDetails>
          <form v-if="redate" class="card" aria-label="Change the invoice dates" @submit.prevent="saveRedate">
            <h2>Change the invoice dates</h2>
            <p class="muted small">For an invoice dated wrongly or with due dates far from the terms. The invoice number {{ o.invoice_no }} stays. The dealer is told.</p>
            <div class="omgrid">
              <label class="f">Invoice date<input v-model="redate.date" type="date" :max="omToday()" required /></label>
              <label class="f">{{ split?.full ? 'Payment due' : 'Deposit due' }}<input v-model="redate.dep" type="date" :min="redate.date" required /></label>
              <label v-if="!split?.full" class="f">Balance due<input v-model="redate.bal" type="date" :min="redate.date" /></label>
            </div>
            <div class="omrow omactions"><button class="btn omb" :disabled="busy">Save the dates</button><button type="button" class="btn ghost omb" @click="redate = null">Cancel</button></div>
          </form>
          <p v-if="isDealer && o.invoiced_on" class="muted small" style="margin: -6px 4px 12px">Invoice {{ o.invoice_no }} issued {{ omDay(o.invoiced_on) }}<template v-if="o.inv_term"> · term: {{ o.inv_term }}</template>. WhatsApp opens with the message ready; to send the PDF too, open the invoice, save it as PDF, then attach it in WhatsApp.</p>
          <p v-if="isDealer && !d.invoice" class="card muted">To fill in the Japan invoice, run supabase/migrations/82_japan_invoice.sql in the Supabase SQL Editor.</p>
          <div v-if="isDealer && !o.invoiced_on && o.status === 'open'" class="card">
            <MoneyIssue v-if="isDealer && !o.invoiced_on && o.status === 'open'" :key="'issue' + o.id + (termsStamp)" :order="o" :busy="busy" :blocked="invDirty" :deposit-pct="d.deposit_pct" :settings="d.settings" @issue="(a) => run('money_invoice', a, 'Invoice issued. The dealer is told.')" />
          </div>

          <div v-if="hub && isDealer" class="card" aria-label="Settlement">
            <h2>Settlement</h2>
            <div class="omkv omgood"><span>Cleared in the Japan account</span><b>{{ money(c.net) }}</b></div>
            <div class="omkv"><span>Floating (sent, not cleared yet)</span><b>{{ money(c.waiting) }}</b></div>
            <div class="omkv total"><span>Still to receive</span><b :class="{ ombad: c.late_days }">{{ money(c.outstanding) }}</b></div>
            <p class="muted small">Payments, the dealer's transfer slips and the bank dates are on the Settlement page.</p>
            <NuxtLink :to="'/settlement/' + o.id" class="btn omb">Open settlement</NuxtLink>
          </div>

          <div v-else-if="!isStock" class="card" aria-label="Payments">
            <h2>Payments{{ isDealer ? ' (Japan account)' : '' }}</h2>
            <p v-if="isDealer" class="muted small">Record the yen that arrived. Anything short, such as bank charges, stays outstanding.</p>
            <p v-if="!d.payments.length" class="muted small">No payment yet.</p>
            <div v-for="p in d.payments" :key="p.id" class="omline">
              <span><b>{{ omWhat[p.kind] }} {{ money(p.amount) }}</b> <span class="chip" :class="omPayState[p.status]?.cls">{{ omPayState[p.status]?.label }}</span><br />
                <span class="muted small">{{ omDay(p.paid_on) }}<template v-if="p.receipt_no"> · {{ p.receipt_no }}</template><template v-if="p.bank_ref"> · ref {{ p.bank_ref }}</template><template v-if="p.sent_myr"> · dealer sent RM{{ p.sent_myr }}</template><template v-if="p.source === 'dealer'"> · slip from the dealer</template><template v-if="p.void_reason"> · {{ p.void_reason }}</template></span></span>
              <span class="omrow">
                <button v-if="p.slip_path" type="button" class="btn ghost sm omb" @click="open(p.slip_path)">View slip</button>
                <button v-if="p.status === 'waiting'" type="button" class="btn sm omb" @click="startPay(p)">Record</button>
                <button v-if="p.status === 'recorded' && isAdmin" type="button" class="btn sm omb" :disabled="busy" @click="confirmPay(p)">Confirm</button>
                <button v-if="p.status === 'confirmed'" type="button" class="btn ghost sm omb" @click="receipt = p">Receipt</button>
                <button v-if="p.status !== 'void' && (p.status !== 'confirmed' || isAdmin)" type="button" class="btn ghost sm omb" @click="voidPay(p)">Void</button>
              </span>
            </div>
            <form v-if="pf" class="omline" style="display: block" @submit.prevent="savePay">
              <b>{{ pf.payment_id ? 'Record the dealer\'s slip' : 'Record a payment' }}</b>
              <div class="omgrid" style="margin-top: 10px">
                <label class="f">For<select v-model="pf.kind"><option v-for="k in kinds" :key="k" :value="k">{{ omWhat[k] }}</option></select></label>
                <label class="f">{{ pf.kind === 'refund' ? 'Amount sent back' : 'Amount that arrived' }}<OmNum v-model="pf.amount" :pre="o.currency === 'JPY' ? '¥' : 'RM'" min="0" step="0.01" required /></label>
                <label class="f">Date on the bank statement<input v-model="pf.paid_on" type="date" :max="d.today" required /></label>
                <label class="f">Bank reference<input v-model="pf.bank_ref" required /></label>
                <label class="f">Note (optional)<input v-model="pf.note" /></label>
                <label v-if="!pf.payment_id" class="f">Slip (optional)<FileDrop v-model="pfFile" accept="application/pdf,image/*" clearable /></label>
              </div>
              <div v-if="pfErr" class="err" style="margin-bottom: 8px">{{ pfErr }}</div>
              <div class="omrow"><button class="btn omb" :disabled="busy">Save (waits for admin)</button><button type="button" class="btn ghost omb" @click="pf = null">Cancel</button></div>
            </form>
            <button v-else-if="o.status === 'open' || c.net > 0" type="button" class="btn omb" style="margin-top: 8px" @click="startPay()">{{ o.status === 'open' ? 'Record a payment' : 'Record a refund' }}</button>
          </div>

          <form class="card" aria-label="Details" @submit.prevent="saveDetails">
            <h2>{{ isDealer || isStock ? 'Shipment' : 'Order, loan and delivery' }}</h2>
            <div class="omgrid">
              <label v-for="f in fields" :key="f.k" class="f">{{ f.label }}
                <select v-if="f.options" v-model="ef[f.k]" :disabled="closed(f.k)"><option v-for="op in f.options" :key="op[0]" :value="op[0]">{{ op[1] }}</option></select>
                <OmNum v-else-if="f.type === 'number'" v-model="ef[f.k]" :pre="unit(f.k).pre" :suf="unit(f.k).suf" step="0.01" min="0" :disabled="closed(f.k)" />
                <input v-else v-model="ef[f.k]" :type="f.type || 'text'" :disabled="closed(f.k)" />
              </label>
              <label class="f omwide">Note (staff only)<textarea v-model="ef.note" rows="3" /></label>
            </div>
            <button class="btn omb" :disabled="busy || !changed">Save changes</button>
          </form>

          <CommissionCard v-if="isAdmin" :order-id="o.id" :stamp="stamp" />

          <div class="card" aria-label="Documents">
            <h2>Documents</h2>
            <p v-if="!d.docs.length" class="muted small">None yet.</p>
            <div v-for="f in d.docs" :key="f.id" class="omline">
              <span>{{ f.name }} <span class="chip" :class="f.dealer_visible ? 'ac' : ''">{{ f.dealer_visible ? 'Dealer can see' : 'Staff only' }}</span></span>
              <span class="omrow"><button type="button" class="btn ghost sm omb" @click="open(f.path)">Open</button>
                <button v-if="isDealer" type="button" class="btn ghost sm omb" @click="run('money_doc_set', { p_doc: f.id, p_visible: !f.dealer_visible })">{{ f.dealer_visible ? 'Hide from dealer' : 'Show to dealer' }}</button>
                <button type="button" class="btn ghost sm omb" @click="removeDoc(f)">Remove</button></span>
            </div>
            <div class="omrow" style="margin-top: 10px">
              <label class="f" style="margin: 0">Upload a document (PDF or photo)<FileDrop accept="application/pdf,image/*" :disabled="busy" @change="addDoc" /></label>
              <label v-if="isDealer" class="omrow small"><input v-model="docVisible" type="checkbox" /> the dealer may see it</label>
            </div>
          </div>

          <details class="card omdet"><summary>History</summary>
            <div v-for="(e, i) in d.events" :key="i" class="omline"><span>{{ e.detail }}</span><span class="muted small">{{ e.by }} · {{ omDay(e.at) }}</span></div>
          </details>
        </div>

        <div style="min-width: 0">
          <div v-if="isDealer && (o.ap_id || o.dealer_id)" class="card" aria-label="Dealer deposit and rating">
            <h2>Dealer terms and rating</h2>
            <template v-if="d.rating"><span class="chip" :class="omRating[d.rating.rating]?.cls">{{ omRating[d.rating.rating]?.label }}</span>
              <p class="small">{{ d.rating.lates }} late in 12 months · longest {{ d.rating.longest }} days<template v-if="d.rating.late_now"> · {{ d.rating.late_now }} days late now</template></p></template>
            <MoneyTerms :dealer-id="o.dealer_id || undefined" :ap-id="o.dealer_id ? undefined : o.ap_id" @missing="termsMissing = $event" @changed="termsStamp++; load()" />
            <template v-if="termsMissing && o.ap_id">
              <label class="f">Deposit for all this dealer's orders (20 to 50)<OmNum v-model="pct" suf="%" min="20" max="50" /></label>
              <button type="button" class="btn ghost omb" style="margin-top: 8px" :disabled="busy || !pct" @click="run('dealer_deposit_set', { p_ap: o.ap_id, p_pct: Number(pct) }, 'Saved. It applies to invoices issued from now on.')">Save %</button>
            </template>
            <p v-if="o.invoiced_on" class="muted small">This invoice keeps the {{ o.dep_value }}% it was issued with.</p>
            <p class="small" style="margin-bottom: 0"><NuxtLink to="/aps" class="ac">Dealers</NuxtLink>: suspend or end a dealer there.<template v-if="d.dealer_status && d.dealer_status !== 'active'"> This dealer is {{ d.dealer_status }}.</template></p>
          </div>
          <div class="card" aria-label="Close the order">
            <h2>{{ isStock ? 'Finish or cancel' : isDealer ? 'Finish, or the dealer refuses' : 'Finish, cancel and refund' }}</h2>
            <p v-if="isStock" class="muted small">A cancelled order earns no commission.</p>
            <p v-else-if="isDealer" class="muted small">A dealer cannot cancel after we buy. If they refuse the car, record the resale and the loss.</p>
            <p v-else class="muted small">Our mistake, or we fail to buy: refund. The customer cancels without a strong reason caused by us: no refund. Loan rejected: the booking is refunded in full.</p>
            <template v-if="o.status !== 'open'"><p>This order is closed ({{ o.status }}<template v-if="o.loss_amount != null">, loss {{ money(o.loss_amount) }}</template>).</p></template>
            <p v-else-if="!isAdmin" class="muted small">Only an admin can close an order.</p>
            <div v-else style="display: grid; gap: 8px">
              <button v-if="!isStock" type="button" class="btn omb" :disabled="busy || c.outstanding > 0" @click="finish">Mark completed</button>
              <label class="f" style="margin: 0">Reason<input v-model="close.reason" /></label>
              <template v-if="isDealer">
                <label class="f" style="margin: 0">Our loss<OmNum v-model="close.loss" pre="¥" min="0" /></label>
                <button type="button" class="btn ghost omb" :disabled="busy || !close.reason.trim() || close.loss === ''" @click="closeAs('resold')">Dealer refused: resold</button>
              </template>
              <label v-if="!isStock" class="f" style="margin: 0">If cancelled, the money is<select v-model="close.refund"><option value="">choose</option><option value="yes">refunded (our mistake or we failed to buy)</option><option value="no">not refunded</option></select></label>
              <button type="button" class="btn ghost omb ombad" :disabled="busy || !close.reason.trim() || (!isStock && !close.refund)" @click="closeAs('cancelled')">Cancel the order</button>
            </div>
          </div>
        </div>
      </div>
      <MoneyReceipt v-if="receipt" :order="o" :pay="receipt" :outstanding="c.outstanding" :account="isDealer ? null : d.settings.my_account" :phone="o.party_phone" @close="receipt = null" />
      <MoneyInvoice v-if="showInv" :order-id="o.id" @close="showInv = false" />
    </template>
  </div>
</template>

<script setup lang="ts">
import { fileDrop } from '../../utils/fileStore'
import type { OmRemindPart } from '../../utils/orderMoney'
const hub = !!useRuntimeConfig().public.hub
const db = useDb()
const route = useRoute()
const { profile } = useAuth()
const isAdmin = computed(() => profile.value?.role === 'admin')
const id = String(route.params.id)
const d = ref<any>(null), loading = ref(true), err = ref(''), msg = ref(''), busy = ref(false)
const o = computed(() => d.value?.order), c = computed(() => d.value?.calc)
const isDealer = computed(() => o.value?.kind === 'dealer')
const isStock = computed(() => o.value?.kind === 'stock')
// the commission card reads again whenever something that changes commission does
const stamp = computed(() => o.value ? [o.value.kind, o.value.status, o.value.yard_on, o.value.arrived_on, o.value.delivered_on, o.value.body_price, o.value.discount, c.value.net, c.value.total].join('|') : '')
const sf = reactive<Record<string, any>>({ party_name: '', party_phone: '', pay_type: 'cash', body_price: '', discount: '', total_price: '', dep_value: '' })
async function sell() {
  const p = Object.fromEntries(Object.entries(sf).map(([k, v]) => [k, v === null || v === undefined ? '' : String(v)]))
  if (p.dep_value) p.dep_mode = 'amount'
  if (await run('money_stock_sell', { p_id: id, p }, 'Sold. Collect the money below.')) window.scrollTo?.(0, 0)
}
const money = (n: unknown) => omFmt(o.value.currency, n)
// A dealer order: the deposit and the balance as two lines (amount, due date, red when late)
const split = computed(() => {
  if (!isDealer.value || !c.value || !o.value || !(c.value.deposit > 0)) return null
  const total = Number(c.value.total), dep = Number(c.value.deposit), today = omToday()
  const pct = o.value.dep_mode === 'percent' ? Number(o.value.dep_value) : Math.round((dep / (total || 1)) * 100)
  const depLeft = Number(c.value.deposit_left), balLeft = Math.max(Number(c.value.outstanding) - depLeft, 0)
  const day = (x?: string | null) => String(x || '').slice(0, 10)
  const late = (x?: string | null) => (x && day(x) < today ? Math.round((Date.parse(today) - Date.parse(day(x))) / 86400000) : 0)
  return { pct, full: dep >= total, depAmt: dep, balAmt: Math.max(total - dep, 0), depLeft, balLeft, depLate: depLeft > 0 && late(o.value.deposit_due) > 0, balLate: balLeft > 0 && late(o.value.balance_due) > 0, depDays: late(o.value.deposit_due), balDays: late(o.value.balance_due) }
})
// The reminder: what is due now (both together when both are); if nothing is due yet, the next unpaid part
const remind = computed(() => {
  const x = split.value, base = { ...o.value, phone: o.value.party_phone, party: o.value.party_name }
  if (!x) return omRemindLink({ ...o.value, ...c.value, phone: o.value.party_phone, party: o.value.party_name })
  if (!o.value.invoiced_on) return ''
  const today = omToday(), day = (v?: string | null) => String(v || '').slice(0, 10)
  const dep: OmRemindPart | null = x.depLeft > 0 ? { what: x.full ? 'Payment' : 'Deposit', pct: x.pct, amount: x.depLeft, due: o.value.deposit_due, late: x.depDays } : null
  const bal: OmRemindPart | null = x.balLeft > 0 && !x.full ? { what: 'Balance', pct: 100 - x.pct, amount: x.balLeft, due: o.value.balance_due, late: x.balDays } : null
  const due = [dep, bal].filter((p): p is OmRemindPart => !!p && !!p.due && day(p.due) <= today)
  const parts = due.length ? due : [dep || bal].filter((p): p is OmRemindPart => !!p)
  return omRemindDealerLink(base, parts)
})

const editLines = ref(false), lines = ref<{ label: string; amount: any }[]>([])
const lineLabel = (label: string | undefined, i: number) => (!label || (i === 0 && /^car price, cif and shipping included$/i.test(label)) ? 'Car price with CIF' : label)
const startLines = () => { lines.value = [{ label: lineLabel(d.value.charges[0]?.label, 0), amount: Number(c.value.total) }]; editLines.value = true }
async function saveLines() { const l = lines.value[0]!; if (await run('money_invoice_amount_set', { p_id: id, p_label: l.label, p_amount: Number(l.amount) }, 'Invoice saved')) editLines.value = false }

// details form: only what was changed is sent
type Field = { k: string; label: string; type?: string; options?: [string, string][] }
const fields = computed<Field[]>(() => {
  const ship: Field[] = [{ k: 'yard_on', label: 'Reached the yard or Japan office', type: 'date' }, { k: 'vessel', label: 'Vessel' }, { k: 'eta', label: 'ETA', type: 'date' }, { k: 'bl_no', label: 'B/L number' }, { k: 'arrived_on', label: 'Arrived at the port in Malaysia', type: 'date' }, { k: 'delivered_on', label: 'Delivered on', type: 'date' }]
  if (o.value.kind === 'stock') return [{ k: 'car', label: 'Car' }, { k: 'bought_on', label: 'Car bought on', type: 'date' }, ...ship.slice(0, 5)]
  if (isDealer.value) return [{ k: 'car', label: 'Car' }, ...ship, { k: 'deposit_due', label: 'Deposit due', type: 'date' }, { k: 'balance_due', label: 'Balance due (set by ETA)', type: 'date' }]
  const loan: Field[] = o.value.pay_type === 'loan' ? [
    { k: 'booking_amount', label: 'Booking', type: 'number' },
    { k: 'loan_status', label: 'Loan', options: [['none', 'Not submitted'], ['submitted', 'Submitted'], ['approved', 'Approved (LOU received)'], ['rejected', 'Rejected']] },
    { k: 'loan_bank', label: 'Bank' }, { k: 'loan_amount', label: 'Loan amount', type: 'number' }, { k: 'lou_date', label: 'LOU date', type: 'date' }, { k: 'unit_agreed_on', label: 'Customer agreed the unit on', type: 'date' }] : []
  return [{ k: 'party_name', label: 'Customer name' }, { k: 'party_phone', label: 'Phone (WhatsApp)' }, { k: 'car', label: 'Car (change it when you source another unit)' },
    { k: 'pay_type', label: 'Payment', options: [['cash', 'Cash'], ['loan', 'Bank loan']] },
    { k: 'body_price', label: 'Car body price', type: 'number' }, { k: 'discount', label: 'Discount given', type: 'number' }, { k: 'total_price', label: 'On-the-road price', type: 'number' },
    { k: 'dep_mode', label: 'Deposit by, for this order', options: [['amount', 'Amount (RM)'], ['percent', '% of body price']] }, { k: 'dep_value', label: 'Deposit amount or %', type: 'number' },
    ...loan, { k: 'deposit_due', label: 'Booking / deposit due', type: 'date' }, { k: 'balance_due', label: 'Balance due', type: 'date' }, { k: 'bought_on', label: 'Car bought on', type: 'date' }, ...ship]
})
const ef = reactive<Record<string, any>>({})
// what shows inside a number box: ringgit, or % for a deposit set by percentage
const unit = (k: string) => (k === 'dep_value' && ef.dep_mode === 'percent' ? { pre: undefined, suf: '%' } : { pre: 'RM', suf: undefined })
const norm = (v: unknown) => (v === null || v === undefined ? '' : String(v))
const patch = computed(() => Object.fromEntries([...fields.value.map((f) => f.k), 'note'].filter((k) => norm(ef[k]) !== norm(o.value?.[k])).map((k) => [k, norm(ef[k])])))
const changed = computed(() => Object.keys(patch.value).length > 0)
const closed = (k: string) => o.value.status !== 'open' && !['note', 'delivered_on'].includes(k)
async function saveDetails() { await run('money_order_save', { p_id: id, p: patch.value }, 'Saved') }
const redate = ref<{ date: string; dep: string; bal: string } | null>(null)
const startRedate = () => { redate.value = { date: String(o.value.invoiced_on).slice(0, 10), dep: String(o.value.deposit_due || '').slice(0, 10), bal: String(o.value.balance_due || '').slice(0, 10) } }
async function saveRedate() { const r = redate.value; if (r && await run('money_invoice_redate', { p_id: id, p_date: r.date, p_deposit_due: r.dep, p_balance_due: r.bal || null }, 'Dates changed. The dealer is told.')) redate.value = null }
const carFileId = ref<string | null>(null)
const invDirty = ref(false)
async function saveInv(x: { p: Record<string, string>; latest: boolean }) { if (await run('money_inv_save', { p_id: id, p: x.p, p_latest_seller: x.latest }, 'Invoice details saved')) window.scrollTo?.(0, 0) }

const pf = ref<any>(null), pfErr = ref(''), pfFile = ref<File | null>(null), receipt = ref<any>(null), showInv = ref(false)
const kinds = computed(() => o.value.status !== 'open' ? ['refund'] : isDealer.value ? ['deposit', 'balance', 'other', 'refund'] : o.value.pay_type === 'loan' ? ['booking', 'deposit', 'balance', 'other', 'refund'] : ['deposit', 'balance', 'other', 'refund'])
function startPay(p?: any) {
  pfErr.value = ''; pfFile.value = null
  const refund = o.value.status !== 'open' || (!p && c.value.refund_due > 0)
  pf.value = p ? { payment_id: p.id, kind: p.kind, amount: Number(p.amount), paid_on: p.paid_on, bank_ref: '', note: '' }
    : { kind: refund ? 'refund' : c.value.next_what || kinds.value[0], amount: refund ? c.value.refund_due || '' : c.value.next_amount || '', paid_on: d.value.today, bank_ref: '', note: '' }
}
async function savePay() {
  busy.value = true; pfErr.value = ''
  try {
    const p: Record<string, string> = Object.fromEntries(Object.entries(pf.value).map(([k, v]) => [k, norm(v)]))
    if (pfFile.value) p.slip_path = await omUpload(db, o.value.ap_id || 'customer', id, pfFile.value)
    const { error } = await db.rpc('money_payment_save', { p_order: id, p })
    if (error) throw error
    pf.value = null; msg.value = 'Recorded. It counts after an admin confirms it.'; await load()
  } catch (e: any) { pfErr.value = e.message } finally { busy.value = false }
}
async function confirmPay(p: any) {
  if (!await askYes(`Confirm ${omWhat[p.kind]} ${money(p.amount)}, bank reference ${p.bank_ref}? Check it against the bank statement first.`, { title: 'Confirm payment', ok: 'Confirm' })) return
  await run('money_payment_confirm', { p_payment: p.id }, 'Confirmed. A receipt number is given.')
}
async function voidPay(p: any) {
  const why = await askText('Why is this payment voided?', { title: 'Void payment', ok: 'Void the payment', danger: true })
  if (why) await run('money_payment_void', { p_payment: p.id, p_reason: why }, 'Voided')
}
const docVisible = ref(false)
async function addDoc(ev: Event) {
  const input = ev.target as HTMLInputElement, file = input.files?.[0]
  if (!file) return
  busy.value = true; err.value = ''
  try {
    const path = await omUpload(db, o.value.ap_id || 'customer', id, file)
    const { error } = await db.rpc('money_doc_add', { p_order: id, p_name: file.name, p_path: path, p_visible: isDealer.value && docVisible.value })
    if (error) throw error
    await load()
  } catch (e: any) { err.value = e.message } finally { busy.value = false; input.value = '' }
}
async function removeDoc(f: any) {
  if (!await askYes(`Remove ${f.name}?`, { title: 'Remove document', ok: 'Remove', danger: true })) return
  if (await run('money_doc_set', { p_doc: f.id, p_visible: false, p_remove: true }, 'Removed')) await fileDrop(db, 'order-files/' + f.path)
}
async function open(path: string) { try { await omOpenFile(db, path) } catch (e: any) { err.value = e.message } }

const close = reactive({ reason: '', loss: '' as any, refund: '' })
async function finish() { if (await askYes('Mark this order completed?', { title: 'Complete order', ok: 'Mark completed' })) await run('money_order_close', { p_id: id, p_status: 'completed' }, 'Completed') }
async function closeAs(status: 'cancelled' | 'resold') {
  if (!await askYes(status === 'resold' ? 'Close this order as refused and resold?' : 'Cancel this order?', { title: status === 'resold' ? 'Close as resold' : 'Cancel order', ok: status === 'resold' ? 'Close as resold' : 'Cancel the order', cancel: 'Keep it', danger: true })) return
  await run('money_order_close', { p_id: id, p_status: status, p_reason: close.reason.trim(), p_loss: status === 'resold' ? Number(close.loss) : null, p_refund: status === 'cancelled' ? !isStock.value && close.refund === 'yes' : null }, 'Order closed')
}

const pct = ref<any>(''), termsMissing = ref(false), termsStamp = ref(0)
const shareLink = computed(() => (o.value?.invoiced_on && c.value ? omInvoiceShareLink(o.value, c.value, o.value.currency) : ''))
async function load() {
  const { data, error } = await db.rpc('money_get', { p_id: id })
  if (error) throw error
  d.value = data
  pct.value = d.value.deposit_pct ?? ''
  if (d.value.order?.kind === 'dealer') carFileId.value = ((await db.rpc('money_order_file', { p_order: id })).data as string | null) || null
  for (const k of [...fields.value.map((f) => f.k), 'note']) ef[k] = norm(d.value.order[k])
}
async function run(fn: string, args: Record<string, unknown>, done = '') {
  busy.value = true; err.value = ''; msg.value = ''
  const { error } = await db.rpc(fn, args)
  busy.value = false
  if (error) { err.value = error.message; window.scrollTo?.(0, 0); return false }
  msg.value = done
  await load().catch((e) => { err.value = e.message })
  return true
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = omMissing(e) ? OM_NOT_READY : e.message } finally { loading.value = false } })
</script>
