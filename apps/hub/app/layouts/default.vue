<template>
  <div v-if="!showShell" class="authshell"><slot /></div>
  <div v-else class="shell">
    <aside class="side hubside">
      <div class="brand"><div class="logo">HUB</div><div><b>PAW-J Hub</b><small>{{ isAdmin ? 'Admin' : isJapan ? 'Japan staff' : 'Staff' }}</small></div></div>
      <nav ref="groupsEl" class="groups" aria-label="Hub menu">
        <div ref="pillEl" class="pill" />
        <template v-for="g in groups" :key="g.title">
          <button v-if="g.title" type="button" class="gl gbtn" :aria-expanded="isOpen(g)" @click="toggle(g)"><span class="gi" v-html="NAV_ICONS[GICON[g.title] || 'lists']" /><span>{{ g.title }}</span><span class="grow" /><span v-if="!isOpen(g) && gBadge(g)" class="n">{{ gBadge(g) }}</span><svg class="chev" :class="{ flip: isOpen(g) }" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m9 6 6 6-6 6" /></svg></button>
          <template v-for="(it, i) in (isOpen(g) ? g.items : [])" :key="it.to">
            <div v-if="it.section && it.section !== g.items[i - 1]?.section" class="gsub">{{ it.section }}</div>
            <NuxtLink :to="it.to" class="gl" :class="{ on: isOn(it), nested: !!g.title, top: !g.title }"><span v-if="!g.title" class="gi" v-html="NAV_ICONS[it.icon]" /><span class="grow">{{ it.label }}</span><span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink>
          </template>
        </template>
      </nav>
      <div class="sidefoot">
        <NuxtLink to="/account" class="acctlink"><b>{{ profile?.contact_name || profile?.company_name || profile?.email }}</b><small>My account</small></NuxtLink>
        <NuxtLink v-if="sysLabel" to="/status" class="sysline"><span class="sdot" :class="sysLevel" />{{ sysLabel }}</NuxtLink>
        <div style="margin-top: 8px"><button class="btn ghost sm" @click="logout">Sign out</button></div>
      </div>
    </aside>
    <main class="main" :class="{ hidehead }"><slot /></main>
    <nav class="tabbar hubbar" aria-label="Hub menu, phone">
      <NuxtLink v-for="it in bar" :key="it.to" :to="it.to" class="tb" :class="{ on: isOn(it) }"><span class="gi" v-html="NAV_ICONS[it.icon]" />{{ it.short || it.label }}<span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink>
      <button type="button" class="tb" :class="{ on: moreOpen }" :aria-expanded="moreOpen" @click="moreOpen = !moreOpen"><span class="gi"><svg viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.8" /><circle cx="12" cy="12" r="1.8" /><circle cx="19" cy="12" r="1.8" /></svg></span>More</button>
    </nav>
    <div v-if="moreOpen" class="back" @click="moreOpen = false">
      <div class="sheet" role="dialog" aria-label="All screens" @click.stop>
        <template v-for="g in groups" :key="g.title">
          <div v-if="g.title" class="gt">{{ g.title }}</div>
          <template v-for="part in parts(g.items)" :key="part.name">
            <div v-if="part.name" class="gsub">{{ part.name }}</div>
            <div class="cells"><NuxtLink v-for="it in part.items" :key="it.to" :to="it.to" class="cell" :class="{ on: isOn(it) }" @click="moreOpen = false"><span class="gi" v-html="NAV_ICONS[it.icon]" /><span>{{ it.label }}</span><span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink></div>
          </template>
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
const newLeads = useState<number | null>('new-leads', () => null)

interface Item { to: string; label: string; short?: string; icon: string; badge?: number | null; section?: string }
const under = (section: string, items: Item[]): Item[] => items.map((i) => ({ ...i, section }))
interface G { title: string; items: Item[] }
const allGroups = computed<G[]>(() => [
  { title: '', items: [{ to: '/', label: 'Home', icon: 'home' }, { to: '/alerts', label: 'Alerts', icon: 'bell', badge: alertCount.value || null }] },
  { title: 'Orders', items: [{ to: '/bid-buy', label: 'Bid & Buy', short: 'Bids', icon: 'bids', badge: bidCount.value || null }, { to: '/bidding-desk', label: 'Bidding desk', icon: 'bids' }, { to: '/reserve', label: 'Reserve', icon: 'orders' }, { to: '/requests', label: 'Sourcing requests', icon: 'request', badge: openRequests.value || null }, { to: '/sales-orders', label: 'Sales orders', short: 'Sales', icon: 'orders' }] },
  { title: 'Japan', items: [{ to: '/car-progress', label: 'Car progress', short: 'Progress', icon: 'orders' }, { to: '/japan/port', label: 'Port', icon: 'orders' }, { to: '/stock', label: 'Stock', icon: 'cars' }, { to: '/japan/estimate', label: 'Export estimate', short: 'Estimate', icon: 'calc' }, { to: '/japan/rates', label: 'Export rates', icon: 'prices' }, { to: '/japan/ports', label: 'Ports & shippers', icon: 'lists' }] },
  // Finance is long, so it is sorted under small headings: money in, money out, the bank, the results, the settings
  { title: 'Finance', items: [{ to: '/finance', label: 'Overview', icon: 'chart' },
    ...under('Money in', [{ to: '/settlement', label: 'Settlement', icon: 'costing' }, { to: '/japan/refunds', label: 'Refunds', icon: 'costing' }]),
    ...under('Money out', [{ to: '/payables', label: 'Payables', icon: 'costing' }, { to: '/payables/payments', label: 'Payments', icon: 'costing' }, { to: '/payables/payees', label: 'Payees', icon: 'users' }, { to: '/commission', label: 'Commission payouts', icon: 'costing' }]),
    ...under('Bank and cash', [{ to: '/reconciliation', label: 'Bank reconciliation', short: 'Bank rec', icon: 'costing' }, { to: '/japan/cash', label: 'Cash flow', short: 'Cash', icon: 'costing' }]),
    ...under('Costs and results', [{ to: '/costing', label: 'Order costing', icon: 'costing' }, ...(isAdmin.value ? [{ to: '/japan/boss', label: 'Boss view', icon: 'chart' }] : [])]),
    ...under('Settings', [...(isAdmin.value ? [{ to: '/japan/commission', label: 'Commission setup', icon: 'costing' }] : []), { to: '/company', label: 'Company profile', icon: 'offer' }])] },
  { title: 'Dealers', items: [{ to: '/aps', label: 'AP holders', icon: 'users', badge: pendingAps.value || null }, { to: '/membership', label: 'Membership', icon: 'upgrade' }, { to: '/introducers', label: 'Introducers', icon: 'users' }, ...(isAdmin.value ? [{ to: '/partners', label: 'Partners', icon: 'customers' }] : []), { to: '/leads', label: 'AP leads', icon: 'request', badge: newLeads.value || null }] },
  { title: 'Cars', items: [{ to: '/bid-one-price', label: 'Bid & One price', icon: 'cars' }, { to: '/ready-stock', label: 'Ready stock', icon: 'cars' }, { to: '/calculator', label: 'Calculator', icon: 'calc' }, { to: '/history', label: 'History price', icon: 'history' }, { to: '/margin', label: 'Margin analysis', icon: 'margin' }, { to: '/explorer', label: 'Market explorer', icon: 'explorer' }] },
  { title: 'Marketing', items: [{ to: '/offer', label: 'Recommend list', icon: 'offer' }, { to: '/autolist', label: 'Daily list', icon: 'offer' }, { to: '/customers', label: 'Walk-in customers', icon: 'customers' }, { to: '/buyer-lists', label: 'Buyer lists', icon: 'lists' }] },
  { title: 'Setup', items: [{ to: '/cif', label: 'CIF rates', icon: 'prices' }, { to: '/review', label: 'Docket review', icon: 'review', badge: reviewCount.value || null }, { to: '/targets', label: 'Scrape targets', icon: 'targets' }, { to: '/market', label: 'Market prices', icon: 'prices' }, { to: '/segments', label: 'Segments', icon: 'segments' }] },
  { title: 'Office', items: [{ to: '/kpi', label: 'KPIs', icon: 'chart' }, { to: '/status', label: 'System status', icon: 'review' }, ...(isAdmin.value ? [{ to: '/staff', label: 'Staff accounts', icon: 'users' }, { to: '/access', label: 'Access control', icon: 'lock' }] : []), { to: '/security', label: 'Security', icon: 'lock' }] },
  { title: 'My', items: [{ to: '/my-commission', label: 'My commission', icon: 'costing' }, { to: '/referrals', label: 'My referrals', icon: 'users' }] },
])
// only the screens this person may open (the address bar and the database apply the same list)
const { can } = useAccess()
const groups = computed(() => allGroups.value.map((g) => ({ ...g, items: g.items.filter((i) => { const k = screenOf(i.to); return !k || can(k.key) }) })).filter((g) => g.items.length))
const all = computed(() => groups.value.flatMap((g) => g.items))
const parts = (items: Item[]) => items.reduce((a: { name: string; items: Item[] }[], it) => { const name = it.section || ''; const last = a[a.length - 1]; if (last && last.name === name) last.items.push(it); else a.push({ name, items: [it] }); return a }, [])
const bar = computed(() => (isJapan.value ? ['/car-progress', '/japan/cash', '/japan/refunds', '/japan/estimate'] : ['/', '/bid-buy', '/sales-orders', '/aps']).map((t) => all.value.find((i) => i.to === t)!).filter(Boolean))
// the longest menu address that fits wins, so Company profile does not also light up a shorter address
const menuPath = computed(() => (route.path === '/japan/port' || route.path.startsWith('/japan/port/') ? '/japan/port' : screenAddress(route.path)))      // a car page lights up Bid & One price, an invoice Sales orders, a car file Car progress
const current = computed(() => all.value.map((i) => i.to).filter((t) => (t === '/' ? menuPath.value === '/' : menuPath.value === t || menuPath.value.startsWith(t + '/'))).sort((a, b) => b.length - a.length)[0] || '')
const isOn = (it: Item) => it.to === current.value
// on a phone the Japan screens show the page name in the menu row, so the page's own heading and description are hidden
const JP_EXACT = ['/stock', '/car-progress', '/japan/port', '/japan/cash', '/japan/refunds', '/japan/estimate', '/japan/ports', '/japan/rates', '/japan/boss', '/japan/commission']
const hidehead = computed(() => JP_EXACT.includes(route.path))
const moreOpen = ref(false)
// the menu is long: each heading opens and closes its screens (the one you are on stays open)
const GICON: Record<string, string> = { Orders: 'orders', Dealers: 'users', Cars: 'cars', Finance: 'costing', Office: 'chart', Japan: 'orders', Marketing: 'offer', Setup: 'targets', My: 'account' }
const opened = ref<string[]>([])
onMounted(() => { try { opened.value = JSON.parse(localStorage.getItem('hub-menu-open') || '[]') } catch { opened.value = [] } })
const isOpen = (g: { title: string; items: Item[] }) => !g.title || opened.value.includes(g.title) || g.items.some(isOn)
const gBadge = (g: { items: Item[] }) => g.items.reduce((n, i) => n + (i.badge || 0), 0)
function toggle(g: { title: string; items: Item[] }) {
  if (g.items.some(isOn)) return
  opened.value = opened.value.includes(g.title) ? opened.value.filter((x) => x !== g.title) : [...opened.value, g.title]
  try { localStorage.setItem('hub-menu-open', JSON.stringify(opened.value)) } catch { /* private mode */ }
}
const groupsEl = ref<HTMLElement>(), pillEl = ref<HTMLElement>()
const { move: movePill } = useSlidePill(groupsEl, pillEl, '.gl.on', true, () => current.value)
watch([groups, opened], () => nextTick(() => movePill(false)))
watch(() => route.path, () => { moreOpen.value = false })

async function loadCounts() {
  if (!showShell.value || !isStaff.value) return
  const [a, b, r, p, q, l, u] = await Promise.all([
    db.from('notifications').select('id', { count: 'exact', head: true }).is('read_at', null),
    db.from('bids').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
    db.from('lot_docket_decisions').select('lot_id', { count: 'exact', head: true }).eq('status', 'review'),
    db.from('profiles').select('id', { count: 'exact', head: true }).eq('role', 'ap_holder').eq('status', 'pending'),
    db.from('sourcing_requests').select('id', { count: 'exact', head: true }).eq('status', 'open'),
    db.from('promo_leads').select('id', { count: 'exact', head: true }).eq('status', 'new'),
    db.from('one_price_buys').select('id', { count: 'exact', head: true }).eq('status', 'to_buy'),      // before database file 117 this has no table: it is then left out
  ])
  if (a.count != null) alertCount.value = a.count
  if (b.count != null) bidCount.value = b.count + (u.error ? 0 : u.count || 0)
  if (r.count != null) reviewCount.value = r.count
  if (p.count != null) pendingAps.value = p.count
  if (q.count != null) openRequests.value = q.count
  if (l.count != null) newLeads.value = l.count
}
let timer: ReturnType<typeof setInterval> | null = null
const tick = () => { if (!showShell.value || !isStaff.value) return; quietly(() => Promise.all([loadCounts(), loadStatus().catch(() => {})])) }      // quietly: a refresh in the background shows no loading box
watch(showShell, tick)
onMounted(() => { tick(); timer = setInterval(tick, 60_000) })
onBeforeUnmount(() => { if (timer) clearInterval(timer) })
async function logout() { await signOut(); await navigateTo('/login') }
</script>

<style scoped>
.hubside { overflow-y: auto; }
.groups { position: relative; display: flex; flex-direction: column; gap: 1px; }
.groups .pill { height: 30px; border-radius: 9px; }
.gbtn { width: 100%; background: none; border: 0; cursor: pointer; text-align: left; font-family: inherit; color: inherit; }
.gbtn:hover { background: var(--s2); } .gl.top, .gl.nested { padding-right: 34px; }   /* the badges line up with the ones on the group headings, which have an arrow after them */
.gsub { font-size: 10.5px; letter-spacing: .08em; text-transform: uppercase; color: var(--mu); opacity: .7; padding: 9px 10px 2px 37px; }
.sheet .gsub { padding: 8px 4px 4px; }
.gl.nested { padding-left: 37px; color: var(--mu); } .gl.nested:hover { color: var(--tx); } .gl.nested.on { color: #1a0b05; }
.chev { width: 14px; height: 14px; transition: transform .25s; } .chev.flip { transform: rotate(90deg); }
.gt { font-size: 11px; letter-spacing: 1px; text-transform: uppercase; color: var(--mu); padding: 10px 10px 3px; }
.gl { position: relative; z-index: 1; display: flex; align-items: center; gap: 10px; padding: 6px 10px; border-radius: 9px; font-size: 13.5px; }
.gl:hover { background: var(--s2); }
.gl.on { color: #1a0b05; font-weight: 700; } .gl.on:hover { background: none; }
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
  .main.hidehead :deep(h1), .main.hidehead :deep(h1 + p), .main.hidehead :deep(h1 + .sub), .main.hidehead :deep(h1 + .muted) { display: none; }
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
