export default defineNuxtRouteMiddleware(async (to) => {
  const { init, user, profile, isStaff, isJapan, isPartnerRole, customerExpired, startCustomerAccess, checkDevice, hasFeature, signOut } = useAuth()
  // a personal list link opens without a login (the long random token is the key)
  if (to.path.startsWith('/t/') || to.path === '/reset') return
  // a walk-in buyer's introducer pages: no sign-in
  // the promo list for AP holders who have no login yet: the secret link is the key
  if (to.path.startsWith('/p/') || to.path.startsWith('/w/')) return      // /w/ = the walk-in customer link
  if (to.path.startsWith('/r/') || to.path.startsWith('/confirm-intro/')) return
  await init()
  // the Terms, the Privacy Policy and About PAW-J: open to everyone, signed in or not
  if (to.path === '/terms' || to.path === '/privacy' || to.path === '/about') return

  if (!user.value) return to.path === '/login' || to.path === '/register' ? undefined : navigateTo({ path: '/login', query: to.fullPath === '/' ? {} : { next: to.fullPath } })
  // screens the admin switched off for this role (hub > Access control > AIM, database update 157)
  const access = useAimAccess()
  // a walk-in customer: only their own cars, only for the time staff set
  if (profile.value?.role === 'customer') {
    // the first visit after the invitation starts the clock; the password page of the invitation link is /reset, which opens above
    if (!profile.value.expires_at) { try { await startCustomerAccess() } catch { /* shown as ended below if it did not start */ } }
    if (customerExpired() || profile.value.status !== 'active') { await signOut(); return navigateTo({ path: '/login', query: { ended: '1' } }) }
    await access.load()
    return to.path === '/' || to.path === '/account' || ((to.path.startsWith('/for-you') || to.path === '/referrals') && access.openPath(to.path)) ? undefined : navigateTo('/')
  }
  // staff and admin work in the hub only
  if (isStaff.value || isJapan.value) { await signOut(); return navigateTo({ path: '/login', query: { staff: '1' } }, { replace: true }) }
  if (to.path === '/login' || to.path === '/register') return navigateTo('/')

  // marketing and distributor: the dealer screens (to show a customer, practice only) plus their own under "My".
  // No plans, membership, payments or referrals; network and team are the distributor's alone.
  const under = (list: string[]) => list.some((p) => to.path === p || to.path.startsWith(p + '/'))
  if (isPartnerRole.value && under(['/upgrade', '/my-plan', '/payments', '/checkout', '/referrals'])) return navigateTo('/')
  if (under(['/network', '/team']) && profile.value?.role !== 'distributor') return navigateTo('/')
  if (under(['/my', '/earnings']) && !isPartnerRole.value) return navigateTo('/')
  await access.load()
  // a suspended Partner dealer still has their payments and invoices
  if (heldDealer(profile.value) && to.path === '/payments') return
  // signed in, but waiting for approval or suspended
  if (!profile.value || profile.value.status !== 'active') return to.path === '/pending' ? undefined : navigateTo('/pending')
  // a dealer on a second device: nothing but the code page until it is confirmed (the database refuses the data anyway)
  if (profile.value.role === 'ap_holder') {
    const lock = useDeviceLock()
    if (lock.state.value !== 'verify' && Date.now() - lock.checkedAt.value > 20_000) await checkDevice()
    if (lock.state.value === 'suspended') return to.path === '/pending' ? undefined : navigateTo('/pending')
    if (lock.state.value === 'verify') return to.path === '/verify' ? undefined : navigateTo('/verify')
  }
  if (to.path.startsWith('/car/')) return navigateTo({ path: '/cars/' + to.path.slice(5), query: to.query })      // old Partner addresses
  if (to.path === '/verify') return navigateTo('/')
  if (to.path === '/pending') return navigateTo('/')

  // old addresses of staff screens (they are in the hub)
  if (['/review', '/bid-buy', '/aps', '/status', '/market', '/buyer-lists', '/kpi', '/segments', '/customers', '/autolist', '/costing', '/offer', '/targets', '/membership', '/money', '/commission', '/my-commission', '/introducers', '/cif'].some((p) => to.path === p || to.path.startsWith(p + '/'))) return navigateTo('/')
  if (!access.openPath(to.path)) return navigateTo('/')
  // screens the dealer's version does not have (hub > Membership > Versions)
  if (profile.value.role === 'ap_holder') {
    const { loadTools, toolOn } = useLook()
    await loadTools()
    if (TOOLS.some((t) => (to.path === t.path || to.path.startsWith(t.path + '/')) && !toolOn(t.key))) return navigateTo('/')
  }
  // screens that belong to a plan feature (the database enforces the same ticks)
  if (['/today', '/margin', '/explorer'].some((p) => to.path.startsWith(p)) && !hasFeature('margin_tools')) return navigateTo('/upgrade?need=margin_tools')
  if (to.path.startsWith('/history') && !hasFeature('price_history')) return navigateTo('/upgrade?need=price_history')
  if (to.path.startsWith('/buylist') && !hasFeature('buy_list')) return navigateTo('/upgrade?need=buy_list')
})
