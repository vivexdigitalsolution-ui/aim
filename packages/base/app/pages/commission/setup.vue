<template>
  <div class="om">
    <NuxtLink to="/commission" class="ac">‹ Commission</NuxtLink>
    <h1 style="margin-top: 8px">Commission setup</h1>
    <p class="sub">Who earns what on each car, in ringgit. A change applies to new orders only.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted">Loading ...</div>
    <template v-else-if="d">
      <div class="card" aria-label="Roles">
        <h2>Roles</h2>
        <p class="muted small">An empty amount means the role earns nothing on that kind of car. Sales is a percentage of the car body price after discount. On company stock, sales and referral count when the car is sold to an end user.</p>
        <details v-for="(r, i) in roles" :key="r.id || 'new' + i" class="cmrole" :open="!r.id" :aria-label="'Role ' + r.name">
          <summary><b>{{ r.name || 'New role' }}</b> <span class="muted small">{{ summary(r) }}<template v-if="!r.active"> · off</template></span></summary>
          <div class="omgrid">
            <label class="f">Role name<input v-model="r.name" /></label>
            <label v-for="k in KINDS" :key="k[0]" class="f">{{ k[1] }}<OmNum v-model="r[k[0]]" :pre="r.calc === 'percent' ? undefined : 'RM'" :suf="r.calc === 'percent' ? '%' : undefined" placeholder="nothing" /></label>
            <template v-if="r.kind === 'company'">
              <label class="f">Higher amount when ticked: name of the tick<input v-model="r.tick_label" placeholder="e.g. PAW stock" /></label>
              <label class="f">Higher amount<OmNum v-model="r.tick_amount" pre="RM" /></label>
              <label class="omrow small"><input v-model="r.tick_on_stock" type="checkbox" /> already ticked on company stock</label>
            </template>
            <label v-if="r.kind !== 'referral'" class="f">Usual person<select v-model="r.usual_person"><option :value="null">choose on each car</option><option v-for="p in d.people.filter((x: any) => x.active)" :key="p.id" :value="p.id">{{ p.name }}</option></select></label>
            <label class="omrow small"><input v-model="r.active" type="checkbox" /> role is on</label>
          </div>
        </details>
        <div class="omrow" style="margin-top: 10px"><button type="button" class="btn ghost omb" @click="add">+ Add a role</button></div>
      </div>

      <div class="card" aria-label="When it is earned">
        <h2>Company roles are earned when</h2>
        <div class="omgrid">
          <label v-for="k in POINTS" :key="k[0]" class="f">{{ k[1] }}<select v-model="s[k[0]]"><option v-for="p in commPoints" :key="p[0]" :value="p[0]">{{ p[1] }}</option></select></label>
          <label class="f">A referred buyer counts for (months)<input v-model="s.referral_months" inputmode="numeric" /></label>
        </div>
        <p class="muted small">Sales and referral are earned when the car is delivered and paid in full. A cancelled order earns nothing.</p>
      </div>
      <div class="omrow" style="margin-bottom: 14px"><button type="button" class="btn omb" :disabled="busy" @click="save">Save setup</button><span v-if="sMsg" role="status" class="small" :class="{ ombad: bad }">{{ sMsg }}</span></div>

      <div class="card" aria-label="People">
        <h2>People who get commission</h2>
        <p class="muted small">Link a name to a staff sign-in so that person sees their own commission. Someone without a sign-in can be listed too.</p>
        <div v-for="p in d.people" :key="p.id" class="omline cmrow">
          <input v-model="p.name" :aria-label="'Name ' + p.name" />
          <select v-model="p.profile_id" :aria-label="'Sign-in of ' + p.name"><option :value="null">no sign-in</option><option v-for="a in accountsFor(p)" :key="a.id" :value="a.id">{{ a.name }} ({{ a.email }})</option></select>
          <label class="omrow small"><input v-model="p.active" type="checkbox" /> active</label>
          <button type="button" class="btn ghost sm omb" :disabled="busy" @click="savePerson(p)">Save</button>
        </div>
        <div class="omline cmrow">
          <input v-model="np.name" aria-label="New person's name" placeholder="Name" />
          <select v-model="np.profile_id" aria-label="New person's sign-in"><option :value="null">no sign-in</option><option v-for="a in accountsFor(np)" :key="a.id" :value="a.id">{{ a.name }} ({{ a.email }})</option></select>
          <button type="button" class="btn omb" :disabled="busy || !np.name.trim()" @click="savePerson(np)">Add person</button>
        </div>
        <div v-if="pMsg" class="small" :class="{ ombad: pBad }" role="status">{{ pMsg }}</div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const d = ref<any>(null), loading = ref(true), err = ref(''), busy = ref(false), sMsg = ref(''), bad = ref(false), pMsg = ref(''), pBad = ref(false)
const roles = ref<any[]>([]), s = reactive<Record<string, any>>({}), np = reactive<any>({ name: '', profile_id: null })
const KINDS: [string, string][] = [['amt_dealer', 'Dealer car'], ['amt_customer', 'Walk-in / pre-order'], ['amt_stock', 'Company stock']]
const POINTS: [string, string][] = [['point_dealer', 'Dealer car'], ['point_customer', 'Walk-in / pre-order'], ['point_stock', 'Company stock']]
const NUMS = ['amt_dealer', 'amt_customer', 'amt_stock', 'tick_amount']
const show = (r: any, k: string) => (r[k] === null || r[k] === undefined || r[k] === '' ? 'nothing' : r.calc === 'percent' ? r[k] + '%' : commRM(r[k]))
const summary = (r: any) => KINDS.map((k) => `${k[1].split(' /')[0]} ${show(r, k[0])}`).join(' · ') + (r.tick_label ? ` · ${r.tick_label} ${commRM(r.tick_amount)}` : '')
const add = () => roles.value.push({ id: null, name: '', kind: 'company', calc: 'fixed', amt_dealer: '', amt_customer: '', amt_stock: '', tick_label: '', tick_amount: '', tick_on_stock: false, usual_person: null, active: true, sort: 100 + roles.value.length })
const accountsFor = (p: any) => d.value.accounts.filter((a: any) => a.id === p.profile_id || !d.value.people.some((x: any) => x.profile_id === a.id && x.id !== p.id))

async function load() {
  const { data, error } = await db.rpc('comm_setup_get')
  if (error) throw error
  d.value = data
  roles.value = (data as any).roles.map((r: any) => ({ ...r, tick_label: r.tick_label || '', ...Object.fromEntries(NUMS.map((k) => [k, r[k] === null ? '' : Number(r[k])])) }))
  Object.assign(s, (data as any).settings)
}
async function save() {
  busy.value = true; sMsg.value = ''; bad.value = false
  const p = {
    roles: roles.value.map((r) => ({ ...r, id: r.id || null, ...Object.fromEntries(NUMS.map((k) => [k, r[k] === '' || r[k] === null ? null : Number(r[k])])) })),
    settings: { point_dealer: s.point_dealer, point_customer: s.point_customer, point_stock: s.point_stock, referral_months: String(s.referral_months).replace(/\D/g, '') },
  }
  const { error } = await db.rpc('comm_setup_save', { p })
  busy.value = false
  if (error) { bad.value = true; sMsg.value = error.message; return }
  sMsg.value = 'Saved'; await load().catch(() => {})
}
async function savePerson(p: any) {
  busy.value = true; pMsg.value = ''; pBad.value = false
  const { error } = await db.rpc('comm_person_save', { p: { id: p.id || '', name: p.name, profile_id: p.profile_id || '', active: p.active ?? true } })
  busy.value = false
  if (error) { pBad.value = true; pMsg.value = error.message; return }
  if (p === np) Object.assign(np, { name: '', profile_id: null })
  pMsg.value = 'Saved'
  // keep unsaved role changes on screen: only the people list is read again
  const { data } = await db.rpc('comm_setup_get')
  if (data) { d.value.people = (data as any).people; d.value.accounts = (data as any).accounts }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = commMissing(e) ? 'To set up commission, run supabase/migrations/83_commission.sql in the Supabase SQL Editor.' : e.message } finally { loading.value = false } })
</script>
