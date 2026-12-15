<template>
  <div v-if="!showShell" class="authshell"><slot /></div>
  <div v-else class="shell">
    <aside class="side">
      <div v-if="isPartner" class="brand pbrand"><img src="/paw-j-partner.png" alt="PAW-J Partner" class="plogo" width="560" height="188" /></div>
      <div v-else class="brand"><div class="logo">AIM</div><div><b>Auction Import Margin</b><small>{{ roleLabel }}</small></div></div>
      <NavPill :items="items" />
      <div class="sidefoot">
        <NuxtLink to="/account" class="acctlink"><b>{{ profile?.company_name || profile?.contact_name || profile?.email }}</b><small>My account</small></NuxtLink>
        {{ profile?.role === 'customer' ? 'Viewing access' : planLabel(planNow) + ' plan' }}
        <div style="margin-top: 8px"><button class="btn ghost sm" @click="logout">Sign out</button></div>
      </div>
    </aside>
    <main class="main">
      <template v-if="isPartnerRole"><MyTabs v-if="onMy" /><DemoBanner v-else /></template>
      <slot />
    </main>
    <nav class="tabbar">
      <NavPill :items="barItems" mobile />
      <button v-if="moreItems.length" type="button" class="morebtn" :class="{ on: moreOpen }" @click="moreOpen = !moreOpen">
        <svg viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></svg><span>More</span>
      </button>
    </nav>
    <div v-if="moreOpen" class="moreback" @click="moreOpen = false">
      <div class="moresheet" @click.stop>
        <NuxtLink v-for="it in moreItems" :key="it.to" :to="it.to" class="moreitem" @click="moreOpen = false"><span class="mi" v-html="NAV_ICONS[it.icon]" /><span v-if="it.locked" class="mlk" title="Part of a paid plan" aria-label="Paid plan" v-html="NAV_ICONS.lock" /><span class="ml">{{ it.short || it.label }}</span><span v-if="it.badge" class="n">{{ it.badge }}</span></NuxtLink>
        <NuxtLink to="/account" class="moreitem" @click="moreOpen = false"><span class="mi" v-html="NAV_ICONS.account" /><span class="ml">Account</span></NuxtLink>
        <button type="button" class="moreitem out" @click="moreOpen = false; logout()"><span class="mi" v-html="NAV_ICONS.signout" /><span class="ml">Sign out</span></button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { NavItem } from '~/components/NavPill.vue'
const { user, profile, hasTier, hasFeature, planNow, planLabel, isPartnerRole, signOut } = useAuth()
const route = useRoute()
const { isPartner, toolOn } = useLook()
const { openPath, isOpen } = useAimAccess()
const showShell = computed(() => !!user.value && profile.value?.status === 'active' && route.path !== '/login' && route.path !== '/pending' && route.path !== '/verify')
const alertCount = useState<number | null>('alert-count', () => null)
const db = useDb()
const { cars: myCars, load: loadMyCars } = useMyCars()
// distributor and marketing show these screens to customers, so nothing on them says what they are
const roleLabel = computed(() => profile.value?.role === 'customer' ? 'Guest' : isPartner.value ? 'Dealer' : 'AP holder')
// their own screens (invite links, network, earnings, team, account) sit behind one "My" button
const MY = ['/my', '/network', '/earnings', '/team', '/account']
const onMy = computed(() => MY.some((p) => route.path === p || route.path.startsWith(p + '/')))
const NOT_FOR_PARTNER = ['/upgrade', '/my-plan', '/payments', '/referrals']
const dealerItems = computed<NavItem[]>(() => profile.value?.role === 'customer' ? [{ to: '/', label: 'Home', short: 'Home', icon: 'home' }, { to: '/for-you', label: 'Cars for you', short: 'Cars', icon: 'cars' }, { to: '/referrals', label: 'My referrals', short: 'Referrals', icon: 'users' }] : [
  { to: '/', label: 'Dashboard', short: 'Home', icon: 'home' },
  { to: '/cars', label: 'Cars', short: 'Cars', icon: 'cars' },
  { to: '/ready-stock', label: 'Ready stock', short: 'Stock', icon: 'cars' },
  ...[{ to: '/today', label: 'Today for you', short: 'Today', icon: 'today', locked: !hasFeature('margin_tools') }, { to: '/margin', label: 'Margin analysis', short: 'Margin', icon: 'margin', locked: !hasFeature('margin_tools') }, { to: '/explorer', label: 'Market explorer', short: 'Explorer', icon: 'explorer', locked: !hasFeature('margin_tools') }],
  { to: '/history', label: 'History price', short: 'History', icon: 'history', locked: !hasFeature('price_history') },
  { to: '/upgrade', label: 'Plans', short: 'Plans', icon: 'upgrade' },
  { to: '/my-plan', label: 'My membership', short: 'Member', icon: 'orders' },
  { to: '/calculator', label: 'Import calculator', short: 'Calc', icon: 'calc' },
  { to: '/buylist', label: 'My buy list', short: 'Buy list', icon: 'buylist', locked: !hasFeature('buy_list') },
  { to: '/watchlist', label: 'Watchlist', short: 'Watch', icon: 'star' },
  { to: '/preferences', label: 'My preferences', short: 'Prefs', icon: 'prefs' },
  { to: '/requests', label: 'Find me a car', short: 'Request', icon: 'request' },
  ...(hasTier('member') || myCars.value.length ? [{ to: '/orders', label: 'My bid orders', short: 'Orders', icon: 'orders' }] : []),      // also a car we arranged for them
  { to: '/payments', label: 'My payments', short: 'Payments', icon: 'costing' },
  { to: '/referrals', label: 'My referrals', short: 'Referrals', icon: 'users' },
  { to: '/alerts', label: 'Alerts', short: 'Alerts', icon: 'bell', badge: alertCount.value || null },
  ...(isPartner.value ? [{ to: '/about', label: 'About PAW-J', short: 'About PAW-J', icon: 'info' }] : []),
])
const allItems = computed<NavItem[]>(() => isPartnerRole.value
  ? [...dealerItems.value.filter((i) => !NOT_FOR_PARTNER.includes(i.to)), { to: MY.find(openPath)!, label: 'My', short: 'My', icon: 'account', match: MY }]      // the first of their own screens that is on (Account always is)
  : dealerItems.value)
// phone bottom bar: 4 main pages + a More button that opens the rest
const moreOpen = ref(false)
watch(() => route.path, () => { moreOpen.value = false })
// a dealer's version may not have every extra screen (hub > Membership > Versions)
const items = computed(() => allItems.value.filter((i) => openPath(i.to) && TOOLS.every((t) => t.path !== i.to || toolOn(t.key))))
const mainTo = computed(() => {
  if (profile.value?.role === 'customer') return ['/', '/for-you'].filter(openPath)
  const usual = ['/', '/cars', '/watchlist', hasTier('member') ? '/orders' : '/calculator'].filter(openPath)
  // a place left empty by a switched-off screen goes to the next screen that is on
  return [...usual, ...items.value.map((i) => i.to).filter((t) => !usual.includes(t))].slice(0, 4)
})
const barItems = computed(() => mainTo.value.map((t) => items.value.find((i) => i.to === t)).filter(Boolean) as NavItem[])
const moreItems = computed(() => (profile.value?.role === 'customer' ? [] : items.value.filter((i) => !mainTo.value.includes(i.to))))
// the number on Alerts, refreshed every minute
async function loadCounts() {
  if (profile.value?.role === 'customer' || !isOpen('alerts')) return
  const a = await db.from('notifications').select('id', { count: 'exact', head: true }).is('read_at', null)
  if (a.count != null) alertCount.value = a.count
}
let timer: ReturnType<typeof setInterval> | null = null
onMounted(() => { quietly(loadCounts); if (profile.value?.role === 'ap_holder' && isOpen('orders')) loadMyCars(); timer = setInterval(() => quietly(loadCounts), 60_000) })
onBeforeUnmount(() => { if (timer) clearInterval(timer) })
async function logout() { await signOut(); await navigateTo('/login') }
</script>

<style scoped>
.pbrand { padding: 6px 8px 14px; } .plogo { width: 100%; max-width: 180px; height: auto; display: block; }
.morebtn { display: none; }
.moreback { display: none; }
@media (max-width: 760px) {
  .tabbar :deep(.navwrap) { flex: 4 1 0; min-width: 0; width: auto; }
  .morebtn { display: flex; flex: 1 1 0; flex-direction: column; align-items: center; justify-content: center; gap: 2px; height: 48px; border: 0; background: none; color: var(--mu); font-size: 10px; border-radius: 10px; cursor: pointer; min-width: 0; }
  .morebtn svg { width: 18px; height: 18px; } .morebtn.on { color: var(--ac); }
  .moreback { display: block; position: fixed; inset: 0; background: rgba(0, 0, 0, .55); z-index: 20; }
  .moresheet { position: absolute; left: 10px; right: 10px; bottom: calc(76px + env(safe-area-inset-bottom)); max-height: 70vh; overflow-y: auto; background: var(--s2); border: 1px solid var(--line); border-radius: 16px; padding: 6px; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 4px; }
  .moreitem { position: relative; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6px; min-height: 84px; padding: 8px 4px; border: 0; background: none; color: inherit; text-decoration: none; text-align: center; border-radius: 12px; cursor: pointer; }
  .moreitem:active { background: var(--s3); } .moreitem.out { color: var(--bad); }
  .moreitem .mi { width: 44px; height: 44px; border-radius: 14px; background: var(--s3); display: grid; place-items: center; color: var(--ac); } .moreitem.out .mi { color: var(--bad); }
  .moreitem .mi :deep(svg) { width: 22px; height: 22px; }
  .moreitem .mlk { position: absolute; top: 4px; left: calc(50% + 6px); width: 20px; height: 20px; border-radius: 50%; background: var(--ac); color: var(--onac, #1a0b05); display: grid; place-items: center; border: 2px solid var(--s2); }
  .moreitem .mlk :deep(svg) { width: 11px; height: 11px; stroke-width: 2.4; }
  .moreitem .ml { font-size: 11.5px; line-height: 1.2; color: var(--tx); overflow-wrap: anywhere; }
  .moreitem .n { position: absolute; top: 4px; right: 14px; font-size: 10px; background: var(--ac); color: var(--onac, #1a0b05); border-radius: 20px; padding: 1px 6px; font-weight: 700; }
}
.acctlink { display: block; text-decoration: none; color: inherit; }
.acctlink small { display: block; color: var(--mu); font-size: 11px; }
</style>
