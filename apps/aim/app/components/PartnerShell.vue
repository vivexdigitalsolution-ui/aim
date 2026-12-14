<template>
  <div class="pshell">
    <header class="topbar">
      <NuxtLink to="/" class="logo"><b>PAW-J</b> Partner</NuxtLink>
      <div class="mbtns">
        <button class="mbtn" :class="{ on: route.path.startsWith('/account') }" title="My account" aria-label="My account" @click="navigateTo('/account')"><RailIcon name="user" /></button>
        <button class="mbtn" title="Log out" aria-label="Log out" @click="logout"><RailIcon name="logout" /></button>
      </div>
    </header>
    <nav class="rail">
      <a v-for="i in items" :key="i.to" :href="i.to" :class="{ on: isOn(i), 'm-hide': hasMore && !i.primary }" :title="i.label" @click.prevent="navigateTo(i.to)">
        <RailIcon :name="i.icon" />{{ i.label }}<span v-if="i.badge" class="badge">{{ i.badge }}</span>
      </a>
      <button v-if="hasMore" class="morebtn" :class="{ on: moreOpen || hiddenActive }" @click="moreOpen = true"><RailIcon name="more" />More<span v-if="hiddenBadge" class="badge">{{ hiddenBadge }}</span></button>
      <span class="spacer" />
      <a href="/account" class="acct" :class="{ on: route.path.startsWith('/account') }" title="My account" @click.prevent="navigateTo('/account')"><RailIcon name="user" />My account</a>
      <button class="logout" @click="logout"><RailIcon name="logout" />Log out</button>
    </nav>
    <main class="page"><slot /></main>

    <!-- phone: everything the bottom bar has no room for -->
    <Transition name="sheet">
      <div v-if="moreOpen" class="sheet-back" @click.self="moreOpen = false">
        <div class="sheet" role="dialog" aria-label="All options">
          <div class="grab" />
          <div class="sgrid">
            <a v-for="i in items" :key="i.to" :href="i.to" :class="{ on: isOn(i) }" @click.prevent="navigateTo(i.to)"><span class="sic"><RailIcon :name="i.icon" /></span>{{ i.label }}<span v-if="i.badge" class="badge">{{ i.badge }}</span></a>
            <a href="/account" :class="{ on: route.path.startsWith('/account') }" @click.prevent="navigateTo('/account')"><span class="sic"><RailIcon name="user" /></span>My account</a>
            <a href="#" class="out" @click.prevent="logout"><span class="sic"><RailIcon name="logout" /></span>Log out</a>
          </div>
        </div>
      </div>
    </Transition>
  </div>
</template>

<script setup lang="ts">
// The Partner version's frame (top bar, slim rail, phone bar with More). Only dealers have it: staff and viewers see the AIM frame.
const { signOut } = useAuth()
const { toolOn } = useLook()
const { openPath } = useAimAccess()
const route = useRoute()
async function logout() { await signOut(); await navigateTo('/login') }

type Item = { to: string; label: string; icon: string; badge?: number | null; primary?: boolean; match?: (p: string) => boolean }
const ICONS: Record<string, string> = { today: 'clock', margin: 'table', explorer: 'target', history: 'clock', buylist: 'orders', preferences: 'settings', requests: 'eye', alerts: 'info' }
// phone: 4 icons + More (a drawer with everything); on a computer the whole rail shows
const items = computed<Item[]>(() => [
  { to: '/', label: 'Home', icon: 'home', primary: true, match: (p) => p === '/' },
  { to: '/cars', label: 'Marketplace', icon: 'cars', primary: true, match: (p) => p.startsWith('/cars') || p.startsWith('/one-price') },
  { to: '/orders', label: 'My orders', icon: 'orders', primary: true },
  { to: '/calculator', label: 'Calculator', icon: 'calc', primary: true },
  { to: '/payments', label: 'My payments', icon: 'table' },
  { to: '/watchlist', label: 'Favourites', icon: 'heart' },
  ...TOOLS.filter((t) => toolOn(t.key)).map((t) => ({ to: t.path, label: t.label, icon: ICONS[t.key]! })),
  { to: '/upgrade', label: 'Plans', icon: 'table' },
  { to: '/my-plan', label: 'My membership', icon: 'user' },
  { to: '/referrals', label: 'My referrals', icon: 'users' },
  { to: '/about', label: 'About PAW-J', icon: 'info' },
].filter((i) => openPath(i.to)))
const hasMore = computed(() => items.value.some((i) => !i.primary))
const moreOpen = ref(false)
watch(() => route.fullPath, () => { moreOpen.value = false })
const isOn = (i: Item) => { const p = route.path.replace(/\/$/, '') || '/'; return i.match ? i.match(p) : p === i.to || p.startsWith(i.to + '/') }
const hiddenActive = computed(() => items.value.some((i) => !i.primary && isOn(i)) || route.path.startsWith('/account'))
const hiddenBadge = computed(() => 0)
</script>
