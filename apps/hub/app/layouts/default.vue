<template>
  <div v-if="!showShell" class="authshell"><slot /></div>
  <div v-else class="shell">
    <aside class="side hubside">
      <div class="brand"><div class="logo">HUB</div><div><b>PAW-J Hub</b><small>{{ isAdmin ? 'Admin' : isJapan ? 'Japan staff' : 'Staff' }}</small></div></div>
      <nav class="groups" aria-label="Hub menu">
        <template v-for="g in groups" :key="g.title">
          <div v-if="g.title" class="gt">{{ g.title }}</div>
          <NuxtLink v-for="it in g.items" :key="it.to" :to="it.to" class="gl" :class="{ on: isOn(it) }"><span class="gi" v-html="NAV_ICONS[it.icon]" /><span class="grow">{{ it.label }}</span><span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink>
        </template>
      </nav>
      <div class="sidefoot">
        <NuxtLink to="/account" class="acctlink"><b>{{ profile?.contact_name || profile?.company_name || profile?.email }}</b><small>My account</small></NuxtLink>
        <NuxtLink v-if="sysLabel" to="/status" class="sysline"><span class="sdot" :class="sysLevel" />{{ sysLabel }}</NuxtLink>
        <div style="margin-top: 8px"><button class="btn ghost sm" @click="logout">Sign out</button></div>
      </div>
    </aside>
    <main class="main"><slot /></main>
    <nav class="tabbar hubbar" aria-label="Hub menu, phone">
      <NuxtLink v-for="it in bar" :key="it.to" :to="it.to" class="tb" :class="{ on: isOn(it) }"><span class="gi" v-html="NAV_ICONS[it.icon]" />{{ it.short || it.label }}<span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink>
      <button type="button" class="tb" :class="{ on: moreOpen }" :aria-expanded="moreOpen" @click="moreOpen = !moreOpen"><span class="gi"><svg viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.8" /><circle cx="12" cy="12" r="1.8" /><circle cx="19" cy="12" r="1.8" /></svg></span>More</button>
    </nav>
    <div v-if="moreOpen" class="back" @click="moreOpen = false">
      <div class="sheet" role="dialog" aria-label="All screens" @click.stop>
        <template v-for="g in groups" :key="g.title">
          <div v-if="g.title" class="gt">{{ g.title }}</div>
          <div class="cells"><NuxtLink v-for="it in g.items" :key="it.to" :to="it.to" class="cell" :class="{ on: isOn(it) }" @click="moreOpen = false"><span class="gi" v-html="NAV_ICONS[it.icon]" /><span>{{ it.label }}</span><span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink></div>
        </template>
        <div class="cells"><NuxtLink to="/account" class="cell" @click="moreOpen = false"><span class="gi" v-html="NAV_ICONS.account" /><span>My account</span></NuxtLink><button type="button" class="cell out" @click="moreOpen = false; logout()"><span class="gi" v-html="NAV_ICONS.signout" /><span>Sign out</span></button></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { user, profile, isStaff, isAdmin, isJapan, signOut } = useAuth()
const route = useRoute()
const showShell = computed(() => !!user.value && (isStaff.value || isJapan.value) && profile.value?.status === 'active' && route.path !== '/login' && route.path !== '/pending' && route.path !== '/reset' && route.path !== '/two-step')
const { level: sysLevel, label: sysLabel, load: loadStatus } = useSystemStatus()
const reviewCount = useState<number | null>('review-count', () => null)
const bidCount = useState<number | null>('bid-count', () => null)
const alertCount = useState<number | null>('alert-count', () => null)
const pendingAps = useState<number | null>('pending-aps', () => null)
const openRequests = useState<number | null>('open-requests', () => null)

interface Item { to: string; label: string; short?: string; icon: string; badge?: number | null }
// Japan staff see the Japan screens only
const JAPAN: Item[] = [{ to: '/japan', label: 'Car files', short: 'Files', icon: 'orders' }, { to: '/japan/refunds', label: 'Refunds', icon: 'costing' }, { to: '/japan/estimate', label: 'Export estimate', short: 'Estimate', icon: 'calc' }, { to: '/japan/rates', label: 'Export rates', short: 'Rates', icon: 'prices' }]
const groups = computed<{ title: string; items: Item[] }[]>(() => isJapan.value ? [{ title: 'Japan', items: JAPAN }] : [
  { title: '', items: [{ to: '/', label: 'Home', icon: 'home' }, { to: '/alerts', label: 'Alerts', icon: 'bell', badge: alertCount.value || null }] },
  { title: 'Orders', items: [{ to: '/bids', label: 'Bid pipeline', short: 'Bids', icon: 'bids', badge: bidCount.value || null }, { to: '/japan', label: 'Japan car files', short: 'Files', icon: 'orders' }, { to: '/money', label: 'Orders & money', short: 'Money', icon: 'costing' }, { to: '/requests', label: 'Sourcing requests', icon: 'request', badge: openRequests.value || null }, { to: '/customers', label: 'Walk-in customers', icon: 'customers' }] },
  { title: 'Dealers', items: [{ to: '/aps', label: 'Dealers', icon: 'users', badge: pendingAps.value || null }, { to: '/membership', label: 'Membership', icon: 'upgrade' }, { to: '/introducers', label: 'Introducers', icon: 'users' }, { to: '/lists', label: 'Dealer lists', icon: 'lists' }] },
  { title: 'Cars', items: [{ to: '/cars', label: 'Cars', icon: 'cars' }, { to: '/calculator', label: 'Calculator', icon: 'calc' }, { to: '/history', label: 'History price', icon: 'history' }, { to: '/margin', label: 'Margin analysis', icon: 'margin' }, { to: '/explorer', label: 'Market explorer', icon: 'explorer' }, { to: '/offer', label: 'Offer report', icon: 'offer' }, { to: '/cif', label: 'CIF rates', icon: 'prices' }, { to: '/review', label: 'Docket review', icon: 'review', badge: reviewCount.value || null }, { to: '/targets', label: 'Scrape targets', icon: 'targets' }] },
  { title: 'Money', items: [{ to: '/costing', label: 'Order costing', icon: 'costing' }, ...(isAdmin.value ? [{ to: '/commission', label: 'Commission', icon: 'costing' }] : []), { to: '/my-commission', label: 'My commission', icon: 'costing' }, { to: '/referrals', label: 'My referrals', icon: 'users' }, { to: '/money/company', label: 'Japan company', icon: 'orders' }] },
  { title: 'Office', items: [{ to: '/kpi', label: 'KPIs', icon: 'chart' }, { to: '/segments', label: 'Segments', icon: 'segments' }, { to: '/market', label: 'Market prices', icon: 'prices' }, { to: '/status', label: 'System status', icon: 'review' }, { to: '/security', label: 'Security', icon: 'lock' }] },
])
const all = computed(() => groups.value.flatMap((g) => g.items))
const bar = computed(() => (isJapan.value ? JAPAN.map((i) => i.to) : ['/', '/bids', '/money', '/aps']).map((t) => all.value.find((i) => i.to === t)!).filter(Boolean))
// the longest menu address that fits wins, so Japan company does not also light up Orders & money
const current = computed(() => all.value.map((i) => i.to).filter((t) => (t === '/' ? route.path === '/' : route.path === t || route.path.startsWith(t + '/'))).sort((a, b) => b.length - a.length)[0] || '')
const isOn = (it: Item) => it.to === current.value
const moreOpen = ref(false)
watch(() => route.path, () => { moreOpen.value = false })

async function loadCounts() {
  if (!showShell.value || !isStaff.value) return
  const [a, b, r, p, q] = await Promise.all([
    db.from('notifications').select('id', { count: 'exact', head: true }).is('read_at', null),
    db.from('bids').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
    db.from('lot_docket_decisions').select('lot_id', { count: 'exact', head: true }).eq('status', 'review'),
    db.from('profiles').select('id', { count: 'exact', head: true }).eq('role', 'ap_holder').eq('status', 'pending'),
    db.from('sourcing_requests').select('id', { count: 'exact', head: true }).eq('status', 'open'),
  ])
  if (a.count != null) alertCount.value = a.count
  if (b.count != null) bidCount.value = b.count
  if (r.count != null) reviewCount.value = r.count
  if (p.count != null) pendingAps.value = p.count
  if (q.count != null) openRequests.value = q.count
}
let timer: ReturnType<typeof setInterval> | null = null
const tick = () => { if (!showShell.value || !isStaff.value) return; loadCounts(); loadStatus().catch(() => {}) }
watch(showShell, tick)
onMounted(() => { tick(); timer = setInterval(tick, 60_000) })
onBeforeUnmount(() => { if (timer) clearInterval(timer) })
async function logout() { await signOut(); await navigateTo('/login') }
</script>

<style scoped>
.hubside { overflow-y: auto; }
.groups { display: flex; flex-direction: column; gap: 1px; }
.gt { font-size: 11px; letter-spacing: 1px; text-transform: uppercase; color: var(--mu); padding: 10px 10px 3px; }
.gl { display: flex; align-items: center; gap: 10px; padding: 6px 10px; border-radius: 9px; font-size: 13.5px; }
.gl:hover { background: var(--s2); }
.gl.on { background: var(--ac); color: #1a0b05; font-weight: 700; }
.gi { display: inline-flex; width: 17px; height: 17px; flex: none; }
.gi :deep(svg) { width: 100%; height: 100%; }
.n { font-size: 10.5px; background: var(--acbg); color: var(--ac2); border-radius: 20px; padding: 1px 7px; font-weight: 700; }
.gl.on .n { background: #1a0b05; color: var(--ac2); }
.acctlink { display: block; } .acctlink small { display: block; color: var(--mu); font-size: 11px; }
.sysline { display: flex; align-items: center; gap: 7px; margin-top: 8px; color: var(--mu); font-size: 12px; }
.sdot { width: 8px; height: 8px; border-radius: 50%; background: var(--mu2); flex: none; }
.sdot.ok { background: var(--ok); } .sdot.warn { background: var(--warn); } .sdot.bad { background: var(--bad); }
.hubbar, .back { display: none; }
@media (max-width: 760px) {
  .hubbar.tabbar { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 2px; }
  .tb { position: relative; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 3px; height: 50px; border: 0; background: none; border-radius: 10px; color: var(--mu); font-size: 10.5px; cursor: pointer; min-width: 0; }
  .tb .gi { width: 19px; height: 19px; }
  .tb.on { background: var(--ac); color: #1a0b05; font-weight: 700; }
  .tb .n { position: absolute; top: 2px; right: 10px; background: var(--ac); color: #1a0b05; }
  .back { display: block; position: fixed; inset: 0; background: rgba(0, 0, 0, .55); z-index: 20; }
  .sheet { position: absolute; left: 10px; right: 10px; bottom: calc(76px + env(safe-area-inset-bottom)); max-height: 74vh; overflow-y: auto; background: var(--s2); border: 1px solid var(--line); border-radius: 16px; padding: 6px; }
  .cells { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 4px; }
  .cell { position: relative; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6px; min-height: 72px; padding: 8px 4px; border: 0; background: var(--s3); border-radius: 12px; font-size: 11.5px; line-height: 1.2; text-align: center; color: inherit; cursor: pointer; }
  .cell .gi { width: 21px; height: 21px; color: var(--ac); }
  .cell.on { outline: 2px solid var(--ac); }
  .cell.out, .cell.out .gi { color: var(--bad); }
  .cell .n { position: absolute; top: 4px; right: 8px; background: var(--ac); color: #1a0b05; }
}
</style>
