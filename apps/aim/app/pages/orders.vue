
<template>
  <div>
    <h1>My bid orders</h1>
    <p class="sub">Your orders and what happened to them.</p>
    <div v-if="err" class="err">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!orders.length && !others.length" class="card muted">No bid orders yet. Open a car in <NuxtLink :to="isOpen2('today') ? '/today' : '/cars'" class="ac">{{ isOpen2('today') ? 'Today for you' : 'Cars' }}</NuxtLink> and place one.</div>

    <div class="grid">
      <div v-for="o in orders" :key="o.id" class="card order">
        <NuxtLink :to="carLink(o)" class="ph"><img v-if="o.lots?.photos?.[0]" :src="o.lots.photos[0]" loading="lazy" alt="" /><span v-else>no photo</span></NuxtLink>
        <div style="min-width: 0">
          <div class="row"><b>{{ o.lots?.brand }} {{ o.lots?.model }}</b><span><span v-if="o.demo" class="chip ac">Practice</span> <span class="chip" :class="STATUS[o.status]?.cls">{{ STATUS[o.status]?.label || o.status }}</span></span></div>
          <div class="muted small">{{ [o.lots?.mfg_year, o.lots?.venue, o.lots?.lot_no && 'lot ' + o.lots.lot_no].filter(Boolean).join(' · ') }}</div>
          <div style="margin-top: 8px">{{ isBuy(o) ? 'Buy price' : 'Your highest bid' }} <b>¥{{ Number(o.max_bid_jpy).toLocaleString('en-US') }}</b></div>
          <div v-if="o.status === 'won' && o.final_price_jpy" class="up">Won at ¥{{ Number(o.final_price_jpy).toLocaleString('en-US') }}</div>
          <div v-else-if="o.status === 'won' && o.your_price_jpy != null" class="up">Your price ¥{{ Number(o.your_price_jpy).toLocaleString('en-US') }} <span class="muted small">{{ o.cif_included ? 'CIF and shipping included' : 'plus CIF and shipping' }}</span></div>
          <div v-if="o.team_note" class="small" style="margin-top: 6px"><span class="muted">Our team:</span> {{ o.team_note }}</div>
          <div v-if="o.status === 'won'" class="tl">
            <div v-for="u in (steps[o.id] || [])" :key="u.id" class="tlrow"><span class="tdot" /><div><b>{{ STAGE[u.stage] }}</b> <span class="muted small">{{ fmtMytDateTime(u.created_at).slice(0, 11) }}</span><div v-if="u.note" class="small muted">{{ u.note }}</div></div></div>
            <div v-if="!(steps[o.id] || []).length" class="muted small">Our team will post the next steps here: payment, deregistration, shipping.</div>
          </div>
          <div v-if="o.status === 'pending' && (isBuy(o) || isOpen(o))" class="row wrap" style="gap: 8px; margin-top: 10px; justify-content: flex-start">
            <NuxtLink :to="carLink(o)" class="btn ghost sm" style="display: inline-flex; align-items: center">{{ isBuy(o) ? 'Open car' : 'Change' }}</NuxtLink>
            <button class="btn ghost sm down" :disabled="busy === o.id" @click="cancel(o)">Cancel</button>
          </div>
          <div v-if="!isBuy(o) && (o.status === 'pending' || o.status === 'placed')" class="muted small" style="margin-top: 6px">{{ isOpen(o) ? 'closes in ' + left(o.lots.bid_deadline) : 'auction closed' }}</div>
        </div>
        <MyCarShipping v-if="carOf[o.id] && hasMore(carOf[o.id])" class="wide" :car="carOf[o.id]" />
        <div v-if="o.demo" class="wide ptrack">
          <span v-for="(t, i) in DEMO_TRACK" :key="t" class="pstep" :class="{ done: i < o.demo.step, now: i === o.demo.step }">{{ i === 0 && isBuy(o) ? 'Buy sent' : t }}</span>
          <button type="button" class="btn ghost sm" @click="step(o)">{{ o.demo.step < DEMO_TRACK.length - 1 ? 'Show next step' : 'Start again' }}</button>
        </div>
      </div>
    </div>

    <template v-if="others.length">
      <h2 style="margin: 18px 0 8px">Cars arranged with our team</h2>
      <div class="grid">
        <div v-for="c in others" :key="c.id" class="card" :aria-label="'Car ' + c.no">
          <div class="row"><b>{{ [c.brand, c.model, c.mfg_year].filter(Boolean).join(' ') }}</b><span class="chip" :class="c.result === 'won' ? 'ok' : 'ac'">{{ c.closed ? 'Completed' : c.result === 'won' ? 'Won' : 'Bidding' }}</span></div>
          <div class="muted small">{{ [c.no, c.chassis_no].filter(Boolean).join(' · ') }}</div>
          <div class="tl">
            <div v-for="u in c.steps" :key="u.id" class="tlrow"><span class="tdot" /><div><b>{{ STAGE[u.stage] }}</b> <span class="muted small">{{ fmtMytDateTime(u.created_at).slice(0, 11) }}</span><div v-if="u.note" class="small muted">{{ u.note }}</div></div></div>
            <div v-if="!c.steps.length" class="muted small">Our team will post the next steps here.</div>
          </div>
          <MyCarShipping :car="c" />
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { timeLeft, fmtMytDateTime, ORDER_STAGE_LABELS } from '@aim/core'

const db = useDb()
const { myBids } = useMyBids()
const now = useNow()
const STAGE: Record<string, string> = ORDER_STAGE_LABELS
const steps = reactive<Record<string, any[]>>({})
const orders = ref<any[]>([]), loading = ref(true), err = ref(''), busy = ref('')
const { cars, load: loadCars } = useMyCars()
const carOf = computed<Record<string, any>>(() => Object.fromEntries(cars.value.filter((c) => c.bid_id).map((c) => [c.bid_id, c])))
const others = computed(() => cars.value.filter((c) => !c.bid_id))      // arranged by phone or message, then linked to this account
const hasMore = (c: any) => !!c.shipment || !!c.docs?.length
const STATUS: Record<string, { label: string; cls: string }> = {
  pending: { label: 'Waiting for our team', cls: 'warn' }, placed: { label: 'Placed at the auction', cls: 'ac' }, won: { label: 'Won', cls: 'ok' },
  lost: { label: 'Not won', cls: '' }, cancelled: { label: 'Cancelled', cls: '' }, rejected: { label: 'Rejected', cls: 'bad' },
}
// practice items of a distributor or marketing account (utils/demoDb.ts)
const { user } = useAuth()
const isBuy = (o: any) => !!o.demo && o.demo.kind !== 'bid'
const { isOpen: isOpen2 } = useAimAccess()      // a link to a screen that is switched off is hidden, photo and all: go to the car page instead
const carLink = (o: any) => (!isBuy(o) ? (isOpen2('margin') ? `/margin?lot=${o.lot_id}` : `/cars/${o.lot_id}`) : o.demo.kind === 'stock' ? `/ready-stock/${o.demo.ref}` : `/one-price/${o.demo.ref}`)
async function step(o: any) { try { demoNext(user.value!.id, o.id); await load() } catch (e: any) { err.value = e.message } }
const isOpen = (o: any) => new Date(o.lots.bid_deadline).getTime() > now.value
const left = (iso: string) => timeLeft(iso, now.value).label

async function load() {
  orders.value = await myBids()
  await loadCars()
  const won = orders.value.filter((o) => o.status === 'won').map((o) => o.id)
  for (const k of Object.keys(steps)) delete steps[k]
  if (won.length) {
    const u = await db.from('order_updates').select('*').in('bid_id', won).order('created_at')
    for (const r of u.data || []) (steps[r.bid_id] ||= []).push(r)
  }
}
async function cancel(o: any) {
  if (!await askYes('Cancel this bid order?', { title: 'Cancel bid order', ok: 'Cancel the order', cancel: 'Keep it', danger: true })) return
  busy.value = o.id
  try { const { error } = await db.rpc('cancel_bid', { p_bid: o.id }); if (error) throw error; await load() } catch (e: any) { err.value = e.message } finally { busy.value = '' }
}
onMounted(async () => { try { await load() } catch (e: any) { err.value = e.message } finally { loading.value = false } })
</script>

<style scoped>
.order { display: grid; grid-template-columns: 120px 1fr; gap: 14px; align-content: start; }
.wide { grid-column: 1 / -1; }
.ptrack { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; border-top: 1px solid var(--line); padding-top: 10px; }
.pstep { font-size: 12px; padding: 4px 9px; border-radius: 20px; border: 1px solid var(--line); color: var(--mu); }
.pstep.done { border-color: var(--ok); color: var(--ok); } .pstep.now { background: var(--ac); border-color: var(--ac); color: #1a0b05; font-weight: 700; }
.ptrack .btn { margin-left: auto; }
.ph { border-radius: 10px; background: var(--s2); overflow: hidden; aspect-ratio: 4 / 3; align-self: start; display: grid; place-items: center; color: var(--mu2); font-size: 11px; text-decoration: none; }
.ph img { width: 100%; height: 100%; object-fit: cover; display: block; }
.down { color: var(--bad); }
.tl { margin-top: 10px; display: grid; gap: 8px; border-left: 2px solid var(--line); padding-left: 12px; }
.tlrow { display: flex; gap: 8px; position: relative; } .tdot { width: 9px; height: 9px; border-radius: 50%; background: var(--ok); margin: 5px 0 0 -18px; flex: none; }
@media (max-width: 560px) { .order { grid-template-columns: 90px 1fr; } }
</style>
