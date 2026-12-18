<template>
  <div>
    <h1>Dealers</h1>
    <p class="sub">One list of every dealer, with or without a login. Approve dealers, set bid limits and agent fee, keep their AP companies, where documents go and (staff app) payment terms. Plans are in Membership. Fee rules and settings can be changed by an admin only.</p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <span v-for="t in tabs" :key="t.key" class="chip tag" :class="{ on: tab === t.key }" @click="tab = t.key">{{ t.label }}</span>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>

    <!-- ── AP HOLDERS ── -->
    <template v-if="tab === 'aps'">
      <div class="row wrap" style="gap: 8px; margin-bottom: 12px">
        <span v-for="s in statuses" :key="s.key" class="chip tag" :class="{ on: filter === s.key }" @click="filter = s.key">{{ s.label }} <small>{{ countOf(s.key) }}</small></span>
        <template v-if="versioned">
          <span class="vsep" />
          <span v-for="v in versionTabs" :key="v.key" class="chip tag" :class="{ on: version === v.key }" @click="version = v.key">{{ v.label }} <small>{{ aps.filter(v.fits).length }}</small></span>
        </template>
        <span class="grow" />
        <input v-model="search" class="sinput" placeholder="Search company, name, phone, email" />
        <button class="btn ghost addbtn" @click="openAdd">+ Add user</button>
        <button class="btn addbtn" @click="dsel = { id: null, name: '', phone: '', whatsapp: '', email: '', notes: '', profile_id: null }">+ Add dealer</button>
      </div>
      <div class="card tcard">
        <table class="t">
          <thead><tr><th>Company</th><th>Contact</th><th>Status</th><th v-if="versioned">Version</th><th>Plan</th><th v-if="versioned">Paid until</th><th v-if="versioned">Cars this period</th><th class="r">Bid limit</th><th class="r">Open orders</th><th>Won</th><th>Last order</th></tr></thead>
          <tr v-for="a in shown" :key="a.id" class="click" tabindex="0" @click="select(a)" @keydown.enter="select(a)">
            <td class="ttl"><b>{{ a.company_name || a.contact_name || a.email || '—' }}</b></td>
            <td data-label="Contact"><span class="stack">{{ a.contact_name }}<span class="small muted">{{ a.phone || a.email }}</span></span></td>
            <td data-label="Status"><span class="chip" :class="a.status === 'active' ? 'ok' : a.status === 'pending' ? 'warn' : 'bad'">{{ a.status === 'pending' ? 'waiting approval' : a.status }}</span></td>
            <td v-if="versioned" data-label="Version"><span class="chip" :class="a.app_version === 'partner' ? 'ac' : ''">{{ a.app_version === 'partner' ? 'Partner' : 'AIM' }}</span></td>
            <td data-label="Plan"><span class="chip" :class="planToday(a) === 'partner' ? 'ac' : planToday(a) === 'member' ? 'ok' : ''">{{ planLabel(planToday(a)) }}{{ renewals[a.id]?.source === 'trial' && planToday(a) !== 'free' ? ' trial' : '' }}</span></td>
            <td v-if="versioned" data-label="Paid until">{{ planToday(a) !== 'free' && a.expires_at ? fmtMytDate(a.expires_at) : '—' }}</td>
            <td v-if="versioned" data-label="Cars this period"><span class="stack"><span>{{ carsNote(a) }}</span><span v-if="renewNote(a)" class="small" :class="atRisk(a) ? 'down' : 'muted'">{{ renewNote(a) }}</span></span></td>
            <td class="r" data-label="Bid limit">{{ yen(a.bid_limit_jpy) }}</td>
            <td class="r" data-label="Open orders">{{ stat(a).open ? stat(a).open + ' · ' + yen(stat(a).openJpy) : '—' }}</td>
            <td data-label="Won">{{ stat(a).won || '—' }}</td>
            <td class="small" data-label="Last order">{{ a.last_order_at ? fmtMytDateTime(a.last_order_at) : 'never' }}</td>
          </tr>
          <tr v-for="d in shownNoLogin" :key="d.id" class="click" tabindex="0" @click="dsel = { ...d }" @keydown.enter="dsel = { ...d }">
            <td class="ttl"><b>{{ d.name }}</b></td>
            <td data-label="Contact"><span class="stack">{{ [d.phone, d.whatsapp ? 'WhatsApp ' + d.whatsapp : null].filter(Boolean).join(' · ') || 'No phone' }}<span class="small muted">{{ d.email }}</span></span></td>
            <td data-label="Status"><span class="chip warn">no login yet</span></td>
            <td v-if="versioned" data-label="Version">—</td>
            <td data-label="Plan">—</td>
            <td v-if="versioned" data-label="Paid until">—</td>
            <td v-if="versioned" data-label="Cars this period">—</td>
            <td class="r" data-label="Bid limit">—</td>
            <td class="r" data-label="Open orders">—</td>
            <td data-label="Won">—</td>
            <td class="small" data-label="Last order">—</td>
          </tr>
          <tr v-if="!shown.length && !shownNoLogin.length"><td colspan="11" class="muted" style="padding: 18px 4px">No one here.</td></tr>
        </table>
      </div>
    </template>

    <!-- ── AGENT FEES ── -->
    <template v-if="tab === 'fees'">
      <div class="row hdr" style="margin-bottom: 10px">
        <p class="muted small" style="margin: 0; max-width: 720px">The fee is charged when a bid is <b>won</b> and saved on that bid, so changing a rule never changes old bids. A dealer with their own rule uses it; everyone else uses the default rule whose price band matches the winning price.</p>
        <button v-if="isAdmin" class="btn" @click="newRule">Add fee rule</button>
      </div>
      <div v-if="!isAdmin" class="chip warn" style="margin-bottom: 10px">Read only: only an admin can change fee rules</div>
      <div class="card tcard">
        <table class="t">
          <thead><tr><th>Name</th><th>Fee</th><th>Winning price band</th><th>Default</th><th>Active</th><th /></tr></thead>
          <tr v-for="r in rules" :key="r.id">
            <td class="ttl"><b>{{ r.name }}</b></td>
            <td data-label="Fee">{{ r.fee_type === 'percent' ? r.fee_value + '% of price' : yen(r.fee_value) + ' flat' }}</td>
            <td data-label="Winning price band">{{ yen(r.min_price_jpy) }} – {{ r.max_price_jpy ? yen(r.max_price_jpy) : 'no limit' }}</td>
            <td data-label="Default"><span class="chip" :class="r.is_default ? 'ok' : ''">{{ r.is_default ? 'yes' : 'no' }}</span></td>
            <td data-label="Active"><span class="chip" :class="r.active ? 'ok' : ''">{{ r.active ? 'yes' : 'no' }}</span></td>
            <td class="r nowrap acts"><template v-if="isAdmin"><button class="btn ghost sm" @click="editRule(r)">Edit</button> <button class="btn ghost sm down" @click="removeRule(r)">Delete</button></template></td>
          </tr>
          <tr v-if="!rules.length"><td colspan="6" class="muted" style="padding: 18px 4px">No fee rules yet.</td></tr>
        </table>
      </div>
    </template>

    <!-- SERVICE LEVELS -->
    <template v-if="tab === 'levels'">
      <div class="row hdr" style="margin-bottom: 10px">
        <p class="muted small" style="margin: 0; max-width: 720px">A service level is a named package with its own agent fee, for example Basic, Professional or Premium. Give a dealer a level on their page. A fee rule pinned to a dealer beats their level; a dealer with no level uses the default fee rules.</p>
        <button v-if="isAdmin" class="btn" @click="lvForm = { name: '', description: '', fee_type: 'flat_jpy', fee_value: 0, active: true, sort_order: levels.length }; lvErr = ''">Add service level</button>
      </div>
      <div v-if="!isAdmin" class="chip warn" style="margin-bottom: 10px">Read only: only an admin can change service levels</div>
      <div class="card tcard">
        <table class="t">
          <thead><tr><th>Name</th><th>Agent fee</th><th>What is included</th><th>Dealers</th><th>Active</th><th /></tr></thead>
          <tr v-for="l in levels" :key="l.id">
            <td class="ttl"><b>{{ l.name }}</b></td><td data-label="Agent fee">{{ l.fee_type === 'percent' ? l.fee_value + '% of price' : yen(l.fee_value) + ' flat' }}</td><td class="small muted" data-label="Included">{{ l.description }}</td>
            <td data-label="Dealers">{{ aps.filter((a) => a.service_level_id === l.id).length }}</td><td data-label="Active"><span class="chip" :class="l.active ? 'ok' : ''">{{ l.active ? 'yes' : 'no' }}</span></td>
            <td class="r nowrap acts"><template v-if="isAdmin"><button class="btn ghost sm" @click="lvForm = { ...l }; lvErr = ''">Edit</button> <button class="btn ghost sm down" @click="removeLevel(l)">Delete</button></template></td>
          </tr>
          <tr v-if="!levels.length"><td colspan="6" class="muted" style="padding: 18px 4px">No service levels yet. Fees work as before until you add some.</td></tr>
        </table>
      </div>
    </template>

    <!-- VOLUME REBATE -->
    <template v-if="tab === 'rebates'">
      <p class="muted small" style="margin: 0 0 10px; max-width: 720px">The more cars a dealer wins in one calendar month (Malaysia time), the bigger the discount on the agent fee of that win. Example: from 3 cars, 10% off. The car being recorded counts. No steps means no rebate.</p>
      <div v-if="!isAdmin" class="chip warn" style="margin-bottom: 10px">Read only: only an admin can change the rebate steps</div>
      <div class="card tcard">
        <table class="t">
          <thead><tr><th>From this many won cars in a month</th><th>Discount on the agent fee</th><th /></tr></thead>
          <tr v-for="r in rebates" :key="r.min_units"><td class="ttl"><b>{{ r.min_units }}</b> won cars in a month</td><td data-label="Discount on the agent fee">{{ r.rebate_pct }}%</td><td class="r acts"><button v-if="isAdmin" class="btn ghost sm down" @click="removeRebate(r)">Delete</button></td></tr>
          <tr v-if="!rebates.length"><td colspan="3" class="muted" style="padding: 18px 4px">No rebate steps yet.</td></tr>
          <tr v-if="isAdmin" class="addrow"><td data-label="From won cars"><NumInput v-model="rb.min_units" placeholder="e.g. 3" /></td><td data-label="Discount %"><span class="pct"><NumInput v-model="rb.rebate_pct" decimal placeholder="e.g. 10" /> %</span></td><td class="r acts"><button class="btn sm" :disabled="!rb.min_units || !rb.rebate_pct" @click="addRebate">Add step</button></td></tr>
        </table>
      </div>
    </template>

    <!-- ── SETTINGS ── -->
    <template v-if="tab === 'settings' && settings">
      <div class="card col">
        <h2>Rules</h2>
        <div class="grid2">
          <label class="f">Car age limit (years)<input v-model.number="settings.max_car_age_years" type="number" min="0" :disabled="!isAdmin" /></label>
          <label class="f">Suspend dealers with no order for (days)<input v-model.number="settings.inactive_suspend_days" type="number" min="1" :disabled="!isAdmin" /></label>
          <label class="f">History price period (weeks)<input v-model.number="settings.history_weeks" type="number" min="1" :disabled="!isAdmin" /></label>
        </div>
        <p class="small muted" style="margin: 0">The car age limit is applied when a car is loaded; changing it does not re-check cars already loaded.</p>
        <div v-if="msg" class="okmsg">{{ msg }}</div>
        <div><button v-if="isAdmin" class="btn" :disabled="busy" @click="saveSettings">Save settings</button><span v-else class="chip warn">Read only: only an admin can change settings</span></div>
      </div>
      <div class="card col" style="margin-top: 14px">
        <h2>Import calculator limits</h2>
        <p class="small muted" style="margin: 0">They are part of each plan now: <NuxtLink to="/membership/settings" class="ac">Membership &gt; Plan settings</NuxtLink>.</p>
      </div>
      <DeviceSettings />
      <div class="card col" style="margin-top: 14px">
        <h2>Housekeeping</h2>
        <p class="small muted" style="margin: 0">Runs every day on its own: deletes cars from past auction days that nobody ordered, deletes old history, and suspends dealers with no order for the number of days above (a dealer with a running paid plan is never suspended this way). You can run it now.</p>
        <div v-if="hk" class="okmsg">{{ hk.lots_deleted }} old cars deleted · {{ hk.history_deleted }} old history rows deleted · {{ hk.ap_suspended }} dealer(s) suspended</div>
        <div><button class="btn ghost" :disabled="busy" @click="runHousekeeping">Run housekeeping now</button></div>
      </div>
    </template>

    <!-- ── ADD A USER ── -->
    <div v-if="nu" class="overlay" @click.self="nu = null">
      <div class="dialog">
        <div class="row"><h2>Add a user</h2><button class="btn ghost sm" @click="nu = null">Close</button></div>
        <p class="small muted" style="margin: 4px 0 10px">We email them an invitation. They choose their own password and the account is active straight away.</p>
        <div class="grid2">
          <label class="f">Email *<input v-model="nu.email" type="email" autocomplete="off" /></label>
          <label class="f">Role
            <select v-model="nu.role"><option value="ap_holder">AP holder</option><option v-if="isAdmin" value="staff">Staff</option><option v-if="isAdmin" value="japan">Japan staff (Japan screens only)</option><option v-if="isAdmin" value="manager">Manager</option><option v-if="isAdmin" value="accounts">Accounts</option><option v-if="isAdmin" value="admin">Admin</option></select>
          </label>
          <label class="f">Company<input v-model="nu.company_name" /></label>
          <label class="f">Contact name<input v-model="nu.contact_name" /></label>
          <label class="f">Phone<input v-model="nu.phone" /></label>
          <label class="f">WhatsApp<input v-model="nu.whatsapp" /></label>
          <template v-if="versioned && (nu.role === 'marketing' || nu.role === 'distributor')">
            <label class="f">Version<select v-model="nu.app_version"><option value="aim">AIM</option><option value="partner">Partner (white)</option></select></label>
          </template>
          <template v-if="nu.role === 'ap_holder'">
            <label v-if="versioned" class="f">Version<select v-model="nu.app_version"><option value="aim">AIM</option><option value="partner">Partner</option></select></label>
            <label class="f">Bid limit per car (¥, 0 = cannot bid yet)<NumInput v-model="nu.bid_limit_jpy" /></label>
            <label class="f" style="grid-column: 1 / -1">Agent fee rule<select v-model="nu.fee_rule_id"><option value="">None yet</option><option v-for="r in rules" :key="r.id" :value="r.id">{{ r.name }}</option></select></label>
          </template>
        </div>
        <div v-if="nuErr" class="err" style="margin-top: 10px">{{ nuErr }}</div>
        <div v-if="nuOk" class="okmsg" style="margin-top: 10px">{{ nuOk }}</div>
        <div style="margin-top: 12px"><button class="btn" :disabled="busy || !nu.email" @click="addUser">Send invitation</button></div>
      </div>
    </div>

    <!-- ── ONE AP HOLDER ── -->
    <div v-if="sel" class="overlay" @click.self="sel = null">
      <div class="dialog">
        <div class="row"><h2>{{ sel.company_name || sel.email }}</h2><button class="btn ghost sm" @click="sel = null">Close</button></div>
        <div class="small muted">{{ [sel.contact_name, sel.phone, sel.whatsapp ? 'WhatsApp ' + sel.whatsapp : null, sel.email].filter(Boolean).join(' · ') }}<br v-if="sel.address" />{{ sel.address }}</div>
        <div v-if="sel.suspended_reason" class="err">Suspended: {{ sel.suspended_reason }}</div>

        <div class="row wrap" style="gap: 8px; justify-content: flex-start">
          <button v-if="sel.status !== 'active'" class="btn" :disabled="busy" @click="setStatus('active')">{{ sel.status === 'pending' ? 'Approve' : 'Reactivate' }}</button>
          <button v-if="sel.status === 'active'" class="btn ghost down" :disabled="busy" @click="setStatus('suspended', 'Suspended by staff')">Suspend</button>
          <span v-if="sel.status === 'pending'" class="muted small">A new dealer starts on Free. The free trial, if it is on, starts at their first sign-in.</span>
        </div>

        <div class="grid2">
          <div class="f"><span>Plan</span><div><b>{{ planLabel(planToday(sel)) }}</b><template v-if="planToday(sel) !== 'free' && sel.expires_at"> until {{ fmtMytDate(sel.expires_at) }}</template> · <NuxtLink :to="`/membership/${sel.id}`" class="ac">Open in Membership</NuxtLink></div></div>
          <label class="f">History price until<input v-model="edit.history_until" type="date" /></label>
          <label class="f">Country (sets the currency they pay in)
            <select v-model="edit.country_code"><option :value="null">Not set</option><option v-for="c in countries" :key="c.code" :value="c.code">{{ c.name }} ({{ c.currency_code }})</option></select>
          </label>
          <label class="f">Highest bid per car (¥)<NumInput v-model="edit.bid_limit_jpy" /></label>
          <label class="f">Total open orders cap (¥, empty = none)<NumInput v-model="edit.open_limit_jpy" /></label>
          <label class="f" style="grid-column: 1 / -1">Service level
            <select v-model="edit.service_level_id"><option :value="null">None</option><option v-for="l in levels.filter((x) => x.active)" :key="l.id" :value="l.id">{{ l.name }} ({{ l.fee_type === 'percent' ? l.fee_value + '%' : yen(l.fee_value) }})</option></select>
          </label>
          <label class="f" style="grid-column: 1 / -1">Agent fee rule (a negotiated rule beats the service level)
            <select v-model="edit.fee_rule_id"><option :value="null">Default rules (by winning price)</option><option v-for="r in rules.filter((x) => x.active)" :key="r.id" :value="r.id">{{ r.name }} ({{ r.fee_type === 'percent' ? r.fee_value + '%' : yen(r.fee_value) }})</option></select>
          </label>
        </div>
        <div class="small muted">{{ stat(sel).open }} open order{{ stat(sel).open === 1 ? '' : 's' }} · {{ stat(sel).won }} won · {{ stat(sel).total }} in total</div>
        <label class="row small" style="justify-content: flex-start; gap: 8px"><input v-model="edit.sees_won_price" type="checkbox" style="width: auto; height: auto" /> This dealer sees the final winning price and pays it (off: they pay the amount they offer)</label>
        <label class="f">Internal notes (never shown to the dealer)<textarea v-model="edit.notes" rows="2" /></label>
        <div v-if="msg" class="okmsg">{{ msg }}</div>
        <div><button class="btn" :disabled="busy" @click="save">Save</button></div>

        <DealerCif :ap-id="sel.id" />

        <ApInvoiceDetails :ap="sel" />

        <DealerParts v-if="dealerOf(sel)" :dealer-id="dealerOf(sel).id" />

        <ApDevices :ap-id="sel.id" :status="sel.status" />

        <div class="contacts">
          <h2 style="font-size: 14px">Other contacts</h2>
          <div v-for="c in contacts" :key="c.id" class="row small" style="padding: 4px 0">
            <span><b>{{ c.name }}</b> {{ [c.position, c.phone, c.email].filter(Boolean).join(' · ') }}</span>
            <button class="btn ghost sm down" @click="removeContact(c)">Remove</button>
          </div>
          <div v-if="!contacts.length" class="muted small">None.</div>
          <div class="row wrap" style="gap: 6px; margin-top: 6px; justify-content: flex-start">
            <input v-model="nc.name" placeholder="Name" style="width: 140px" /><input v-model="nc.position" placeholder="Position" style="width: 120px" /><input v-model="nc.phone" placeholder="Phone" style="width: 130px" />
            <button class="btn ghost sm" :disabled="!nc.name.trim()" @click="addContact">Add</button>
          </div>
        </div>
      </div>
    </div>

    <!-- ── A DEALER WITH NO LOGIN YET, OR A NEW DEALER ── -->
    <DealerBox v-if="dsel" :key="dsel.id || 'new'" :dealer="dsel" :versioned="versioned" @close="dsel = null" @changed="loadDealers" />

    <!-- ONE SERVICE LEVEL -->
    <div v-if="lvForm" class="overlay" @click.self="lvForm = null">
      <div class="dialog">
        <h2>{{ lvForm.id ? 'Edit service level' : 'New service level' }}</h2>
        <label class="f">Name<input v-model="lvForm.name" placeholder="e.g. Professional" /></label>
        <label class="f">What is included<textarea v-model="lvForm.description" rows="2" placeholder="e.g. pre-bid check, sheet translation, priority bidding" /></label>
        <div class="grid2">
          <label class="f">Fee type<select v-model="lvForm.fee_type"><option value="flat_jpy">Flat amount (¥)</option><option value="percent">Percent of winning price</option></select></label>
          <label class="f">{{ lvForm.fee_type === 'percent' ? 'Percent (%)' : 'Amount (¥)' }}<NumInput v-model="lvForm.fee_value" decimal /></label>
        </div>
        <label class="row small" style="justify-content: flex-start"><input v-model="lvForm.active" type="checkbox" style="width: auto; height: auto" /> Active</label>
        <div v-if="lvErr" class="err">{{ lvErr }}</div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start"><button class="btn" @click="saveLevel">Save</button><button class="btn ghost" @click="lvForm = null">Cancel</button></div>
      </div>
    </div>

    <!-- ── ONE FEE RULE ── -->
    <div v-if="form" class="overlay" @click.self="form = null">
      <div class="dialog">
        <h2>{{ form.id ? 'Edit fee rule' : 'New fee rule' }}</h2>
        <label class="f">Name<input v-model="form.name" /></label>
        <div class="grid2">
          <label class="f">Type<select v-model="form.fee_type"><option value="flat_jpy">Flat amount (¥)</option><option value="percent">Percent of winning price</option></select></label>
          <label class="f">{{ form.fee_type === 'percent' ? 'Percent (%)' : 'Amount (¥)' }}<NumInput v-model="form.fee_value" decimal /></label>
          <label class="f">Winning price from (¥)<NumInput v-model="form.min_price_jpy" /></label>
          <label class="f">Winning price below (¥, empty = no limit)<NumInput v-model="form.max_price_jpy" /></label>
        </div>
        <label class="row small" style="justify-content: flex-start"><input v-model="form.is_default" type="checkbox" style="width: auto; height: auto" /> Default rule (used when the dealer has none of their own)</label>
        <label class="row small" style="justify-content: flex-start"><input v-model="form.active" type="checkbox" style="width: auto; height: auto" /> Active</label>
        <div v-if="formErr" class="err">{{ formErr }}</div>
        <div class="row wrap" style="gap: 8px; justify-content: flex-start"><button class="btn" @click="saveRule">Save</button><button class="btn ghost" @click="form = null">Cancel</button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { fmtMytDateTime } from '@aim/core'

const db = useDb()
const { isAdmin, planLabel } = useAuth()
/** The plan that counts today: past its end date it is Free. */
const planToday = (a: any) => (a?.expires_at && new Date(a.expires_at).getTime() <= Date.now() ? 'free' : a?.tier || 'free')
const fmtMytDate = (iso: string) => new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' })
const tabs = [{ key: 'aps', label: 'Dealers' }, { key: 'fees', label: 'Agent fees' }, { key: 'levels', label: 'Service levels' }, { key: 'rebates', label: 'Volume rebate' }, { key: 'settings', label: 'Settings' }]
const route = useRoute()
const tab = ref(tabs.some((x) => x.key === route.query.tab) ? String(route.query.tab) : 'aps'), err = ref(''), msg = ref(''), busy = ref(false)
const levels = ref<any[]>([]), rebates = ref<any[]>([]), lvForm = ref<any>(null), lvErr = ref(''), rb = reactive({ min_units: null as number | null, rebate_pct: null as number | null })
const aps = ref<any[]>([]), rules = ref<any[]>([]), bids = ref<any[]>([]), settings = ref<any>(null), hk = ref<any>(null)
const filter = ref('all'), search = ref('')
// AIM and Partner dealers (database update 88; before it the column and these chips stay away)
const version = ref('all'), renewals = ref<Record<string, any>>({})
const versioned = computed(() => aps.value.some((a) => a.app_version))
const atRisk = (a: any) => { const r = renewals.value[a.id]; return !!r && r.needs_car && !r.can_renew }
const versionTabs = [{ key: 'all', label: 'Both versions', fits: () => true }, { key: 'aim', label: 'AIM', fits: (a: any) => a.app_version === 'aim' }, { key: 'partner', label: 'Partner', fits: (a: any) => a.app_version === 'partner' }, { key: 'risk', label: 'Renewal at risk', fits: atRisk }]
/** The car condition, for dealers whose version asks for one. */
const rn = (a: any) => { const r = renewals.value[a.id]; return r && r.needs_car && !r.first ? r : null }
const carsNote = (a: any) => { const r = rn(a); return r ? `${r.cars} of ${r.cars_needed}` : renewals.value[a.id]?.source === 'trial' ? 'not counted' : '—' }
const renewNote = (a: any) => { const r = rn(a); return r ? (r.can_renew ? 'can renew' : 'cannot renew yet') : '' }
const nu = ref<any>(null), nuErr = ref(''), nuOk = ref('')
function openAdd() { nu.value = { email: '', role: 'ap_holder', company_name: '', contact_name: '', phone: '', whatsapp: '', bid_limit_jpy: 0, fee_rule_id: '', app_version: 'aim' }; nuErr.value = ''; nuOk.value = '' }
async function addUser() {
  busy.value = true; nuErr.value = ''; nuOk.value = ''
  try {
    const { data, error } = await db.functions.invoke('create-user', { body: { ...nu.value, redirect_to: (['ap_holder', 'marketing', 'distributor'].includes(nu.value.role) ? outsiderUrl(nu.value.app_version) : location.origin) + '/reset' } })      // a dealer chooses the password on the dealers' site, staff on this one
    if (error) { let m = error.message; try { const b = await (error as any).context?.json?.(); if (b?.error) m = b.error } catch { /* keep */ } throw new Error(m) }
    if (data?.error) throw new Error(data.error)
    // an older copy of the account function does not know the Japan role and would make a dealer instead
    if (nu.value.role === 'japan' && data.role !== 'japan') throw new Error('The invitation went out, but the account function is an old copy: this account was made as a dealer. Deploy create-user again, then delete that account and invite once more.')
    nuOk.value = `Invitation sent to ${data.email}.`
    await load()
  } catch (e: any) { nuErr.value = e.message } finally { busy.value = false }
}
const countries = ref<any[]>([])
const sel = ref<any>(null), edit = reactive<any>({}), contacts = ref<any[]>([]), nc = reactive({ name: '', position: '', phone: '' })
const form = ref<any>(null), formErr = ref('')
const statuses = [{ key: 'all', label: 'All' }, { key: 'pending', label: 'Waiting approval' }, { key: 'active', label: 'Active' }, { key: 'suspended', label: 'Suspended' }, { key: 'nologin', label: 'No login yet' }]
const yen = (n: unknown) => (n == null || n === '' ? '—' : '¥' + Math.round(Number(n)).toLocaleString('en-US'))

// every dealer is one record (dealers); a dealer with a login also has a profile (aps). The ones with no login yet are listed with the others.
const dealers = ref<any[]>([]), dsel = ref<any>(null)
const dealerOf = (a: any) => dealers.value.find((d) => d.profile_id === a?.id) || null
const noLogin = computed(() => dealers.value.filter((d) => !d.profile_id))
const countOf = (k: string) => (k === 'all' ? aps.value.length + noLogin.value.length : k === 'nologin' ? noLogin.value.length : aps.value.filter((a) => a.status === k).length)
const shownNoLogin = computed(() => {
  if (!(filter.value === 'all' || filter.value === 'nologin') || version.value !== 'all') return []
  const s = search.value.trim().toLowerCase()
  return noLogin.value.filter((d) => !s || [d.name, d.phone, d.whatsapp, d.email].some((x) => String(x || '').toLowerCase().includes(s)))
})
async function loadDealers() {
  const r = await db.from('dealers').select('*').order('name').limit(3000)
  if (r.error) { dealers.value = []; return }      // before file 99
  dealers.value = r.data || []
  if (dsel.value?.id) { const d = dealers.value.find((x) => x.id === dsel.value.id); if (d) dsel.value = { ...d } }
}
const shown = computed(() => {
  const s = search.value.trim().toLowerCase()
  const v = versionTabs.find((x) => x.key === version.value)!
  if (filter.value === 'nologin') return []
  return aps.value.filter((a) => v.fits(a) && (filter.value === 'all' || a.status === filter.value) && (!s || [a.company_name, a.contact_name, a.phone, a.email].some((v) => (v || '').toLowerCase().includes(s))))
})
const statMap = computed(() => {
  const m = new Map<string, { open: number; openJpy: number; won: number; total: number }>()
  for (const b of bids.value) {
    const s = m.get(b.ap_id) || m.set(b.ap_id, { open: 0, openJpy: 0, won: 0, total: 0 }).get(b.ap_id)!
    s.total++
    if (b.status === 'won') s.won++
    if (b.status === 'pending' || b.status === 'placed') { s.open++; s.openJpy += Number(b.max_bid_jpy) }
  }
  return m
})
const stat = (a: any) => statMap.value.get(a.id) || { open: 0, openJpy: 0, won: 0, total: 0 }

async function load() {
  err.value = ''
  const [a, r, b, s, lv, rbt] = await Promise.all([
    db.from('profiles').select('*').eq('role', 'ap_holder').order('created_at', { ascending: false }),
    db.from('fee_rules').select('*').order('min_price_jpy').order('name'),
    db.from('bids').select('ap_id,status,max_bid_jpy').limit(20000),
    db.from('app_settings').select('*').maybeSingle(),
    db.from('service_levels').select('*').order('sort_order').order('name'),
    db.from('volume_rebates').select('*').order('min_units'),
  ])
  const bad = [a, r, b, s, lv, rbt].find((x) => x.error)
  if (bad) { err.value = bad.error!.message; return }
  const rn = await db.rpc('membership_renewals')
  renewals.value = rn.error ? {} : (rn.data as any) || {}
  const co = await db.from('countries').select('code,name,currency_code').order('name')   // empty until migration 126 is run
  countries.value = co.error ? [] : co.data || []
  aps.value = a.data || []; rules.value = r.data || []; bids.value = b.data || []; settings.value = s.data; levels.value = lv.data || []; rebates.value = rbt.data || []
  if (sel.value) select(aps.value.find((x) => x.id === sel.value.id) || null)
}
async function select(a: any | null) {
  sel.value = a; msg.value = ''
  if (!a) return
  const n = await db.from('ap_notes').select('notes').eq('ap_id', a.id).maybeSingle()   // staff-only table: a dealer can read their own profile row, never this
  const tm = await db.from('dealer_terms').select('sees_won_price').eq('ap_id', a.id).maybeSingle()
  edit.sees_before = edit.sees_won_price = tm.data?.sees_won_price === true
  Object.assign(edit, { country_code: a.country_code || null, bid_limit_jpy: a.bid_limit_jpy, open_limit_jpy: a.open_limit_jpy, fee_rule_id: a.fee_rule_id, service_level_id: a.service_level_id || null, history_until: a.history_until, notes: n.data?.notes || '' })
  const { data } = await db.from('ap_contacts').select('*').eq('ap_id', a.id).order('created_at')
  contacts.value = data || []
}
async function save() {
  busy.value = true; msg.value = ''; err.value = ''
  const { error } = await db.from('profiles').update({
    bid_limit_jpy: Number(edit.bid_limit_jpy) || 0, open_limit_jpy: edit.open_limit_jpy === '' || edit.open_limit_jpy == null ? null : Number(edit.open_limit_jpy),
    fee_rule_id: edit.fee_rule_id || null, service_level_id: edit.service_level_id || null, history_until: edit.history_until || null,
  }).eq('id', sel.value.id)
  const ct = error || (edit.country_code || null) === (sel.value.country_code || null) ? null : await db.rpc('ap_country_set', { p_ap: sel.value.id, p_country: edit.country_code || null })
  if (ct?.error) { busy.value = false; err.value = ct.error.message; return }
  const nt = error ? null : await db.from('ap_notes').upsert({ ap_id: sel.value.id, notes: edit.notes || null, updated_at: new Date().toISOString() }, { onConflict: 'ap_id' })
  // saved only when it changed: it also changes this dealer's orders that have no result yet
  const tm = error || nt?.error || edit.sees_won_price === edit.sees_before ? null : await db.rpc('dealer_won_price_set', { p_ap: sel.value.id, p_sees: edit.sees_won_price })
  busy.value = false
  if (error || nt?.error || tm?.error) { err.value = (error || nt?.error || tm!.error)!.message; return }
  await load(); msg.value = 'Saved'
}
async function setStatus(status: string, reason: string | null = null) {
  busy.value = true; err.value = ''
  const patch: any = { status, suspended_reason: reason }
  const { error } = await db.from('profiles').update(patch).eq('id', sel.value.id)
  busy.value = false
  if (error) { err.value = error.message; return }
  await load()
}
async function addContact() {
  const { error } = await db.from('ap_contacts').insert({ ap_id: sel.value.id, name: nc.name.trim(), position: nc.position.trim() || null, phone: nc.phone.trim() || null })
  if (error) { err.value = error.message; return }
  Object.assign(nc, { name: '', position: '', phone: '' }); await select(sel.value)
}
async function removeContact(c: any) { await db.from('ap_contacts').delete().eq('id', c.id); await select(sel.value) }

const newRule = () => { form.value = { name: '', fee_type: 'flat_jpy', fee_value: 0, min_price_jpy: 0, max_price_jpy: null, is_default: true, active: true }; formErr.value = '' }
const editRule = (r: any) => { form.value = { ...r }; formErr.value = '' }
async function saveRule() {
  const f = form.value
  if (!f.name?.trim()) { formErr.value = 'Give it a name'; return }
  const row = { name: f.name.trim(), fee_type: f.fee_type, fee_value: Number(f.fee_value) || 0, min_price_jpy: Number(f.min_price_jpy) || 0, max_price_jpy: f.max_price_jpy === '' || f.max_price_jpy == null ? null : Number(f.max_price_jpy), is_default: !!f.is_default, active: !!f.active }
  const { error } = f.id ? await db.from('fee_rules').update(row).eq('id', f.id) : await db.from('fee_rules').insert(row)
  if (error) { formErr.value = error.message; return }
  form.value = null; await load()
}
async function removeRule(r: any) {
  if (!await askYes(`Delete “${r.name}”? Dealers using it fall back to the default rules.`, { title: 'Delete fee rule', ok: 'Delete', danger: true })) return
  const { error } = await db.from('fee_rules').delete().eq('id', r.id)
  if (error) { err.value = error.message; return }
  await load()
}
async function saveLevel() {
  const f = lvForm.value
  if (!f.name?.trim()) { lvErr.value = 'Give it a name'; return }
  const row = { name: f.name.trim(), description: f.description?.trim() || null, fee_type: f.fee_type, fee_value: Number(f.fee_value) || 0, active: !!f.active, sort_order: f.sort_order ?? 0 }
  const { error } = f.id ? await db.from('service_levels').update(row).eq('id', f.id) : await db.from('service_levels').insert(row)
  if (error) { lvErr.value = error.message; return }
  lvForm.value = null; await load()
}
async function removeLevel(l: any) {
  if (!await askYes('Delete "' + l.name + '"? Dealers on it go back to the default fee rules.', { title: 'Delete service level', ok: 'Delete', danger: true })) return
  const { error } = await db.from('service_levels').delete().eq('id', l.id)
  if (error) { err.value = error.message; return }
  await load()
}
async function addRebate() {
  const { error } = await db.from('volume_rebates').upsert({ min_units: rb.min_units, rebate_pct: rb.rebate_pct }, { onConflict: 'min_units' })
  if (error) { err.value = error.message; return }
  rb.min_units = rb.rebate_pct = null; await load()
}
async function removeRebate(r: any) { const { error } = await db.from('volume_rebates').delete().eq('min_units', r.min_units); if (error) err.value = error.message; else await load() }
async function saveSettings() {
  busy.value = true; msg.value = ''; err.value = ''
  const s = settings.value
  const { error } = await db.from('app_settings').update({ max_car_age_years: s.max_car_age_years, inactive_suspend_days: s.inactive_suspend_days, history_weeks: s.history_weeks, updated_at: new Date().toISOString() }).eq('id', true)
  busy.value = false
  if (error) { err.value = error.message; return }
  msg.value = 'Saved'
}
async function runHousekeeping() {
  busy.value = true; err.value = ''; hk.value = null
  const { data, error } = await db.rpc('housekeeping')
  busy.value = false
  if (error) { err.value = error.message; return }
  hk.value = data
}
onMounted(() => { load(); loadDealers() })
</script>

<style scoped>
.vsep { width: 1px; align-self: stretch; background: var(--line); margin: 0 4px; }
.t { width: 100%; border-collapse: collapse; } .t th { text-align: left; color: var(--mu); font-weight: 500; font-size: 12px; padding: 10px 6px; }
.t td { padding: 10px 6px; border-top: 1px solid var(--line); vertical-align: top; } .r { text-align: right; } .nowrap { white-space: nowrap; }
.t tr.click { cursor: pointer; } .t tr.click:hover td { background: var(--s2); }
.col { display: grid; gap: 12px; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.f { display: grid; gap: 5px; color: var(--mu); font-size: 12px; } .f input, .f select, .f textarea { width: 100%; }
textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: var(--tx); font: inherit; outline: none; resize: vertical; }
.overlay { position: fixed; inset: 0; background: rgba(0, 0, 0, .6); display: grid; place-items: center; z-index: 20; padding: 16px; overflow: auto; }
.dialog { background: var(--s1); border: 1px solid var(--line); border-radius: var(--r); padding: 20px; width: 100%; max-width: 640px; display: grid; gap: 14px; max-height: calc(100vh - 32px); overflow: auto; }
.contacts, .payterms { border-top: 1px solid var(--line); padding-top: 12px; }
.down { color: var(--bad); }
.tcard { overflow-x: auto; padding: 4px 14px; }
.stack { display: grid; gap: 1px; }
.addrow input { width: 110px; } .pct { display: inline-flex; align-items: center; gap: 6px; }
.sinput { width: 280px; max-width: 100%; }
@media (max-width: 640px) { .grid2 { grid-template-columns: 1fr; } }
@media (max-width: 760px) {
  /* a table is too wide for a phone: every row becomes a card with its labels */
  .tcard { background: none; border: 0; box-shadow: none; padding: 0; overflow: visible; }
  .t thead { display: none; }
  .t, .t tbody, .t tr { display: block; width: 100%; }
  .t tr { background: var(--s1); border: 1px solid var(--line); border-radius: 12px; padding: 8px 14px; margin: 0 0 10px; }
  .t td { display: flex; justify-content: space-between; align-items: center; gap: 14px; border: 0 !important; padding: 5px 0 !important; text-align: right !important; background: none !important; }
  .t td[data-label]::before { content: attr(data-label); color: var(--mu); font-size: 12.5px; text-align: left; flex: none; }
  .t td .stack { justify-items: end; text-align: right; }
  .t td.ttl { justify-content: flex-start; font-size: 16px; text-align: left !important; padding: 4px 0 8px !important; margin-bottom: 4px; border-bottom: 1px solid var(--line) !important; }
  .t td.acts { justify-content: flex-end; padding-top: 10px !important; }
  .addrow input { width: 150px; } .addrow .pct { justify-content: flex-end; }
  .hdr { flex-direction: column; align-items: stretch; gap: 10px; } .hdr .btn { width: 100%; }
  .sinput { width: 100% !important; flex: 1 1 100%; } .addbtn { width: 100%; }
  .vsep { display: none; }
}
</style>
