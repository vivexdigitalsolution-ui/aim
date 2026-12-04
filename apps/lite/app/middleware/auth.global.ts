export default defineNuxtRouteMiddleware(async (to) => {
  const { init, user, profile, isStaff, checkDevice } = useAuth()
  if (to.path === '/reset') return       // the e-mail link to choose a new password
  if (to.path.startsWith('/r/') || to.path.startsWith('/confirm-intro/')) return       // a walk-in buyer's introducer pages: no sign-in
  await init()
  if (to.path === '/about') return       // the PAW-J introduction: open to everyone, signed in or not
  if (!user.value) return to.path === '/login' ? undefined : navigateTo('/login')
  if (to.path === '/login') return navigateTo('/')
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
  if (to.path === '/verify') return navigateTo('/')
  if (to.path === '/pending') return navigateTo('/')
  // dealers' own pages: staff place the dealers' bids in the Bid queue, they have no favourites or orders of their own
  if (['/orders', '/watchlist'].some((p) => to.path.startsWith(p)) && isStaff.value) return navigateTo('/')
  // dealer-office pages: staff only (the server enforces it too)
  if (['/bids', '/aps', '/offer', '/targets', '/cif', '/money', '/commission', '/my-commission', '/introducers'].some((p) => to.path.startsWith(p)) && !isStaff.value) return navigateTo('/')
  if (to.path.startsWith('/payments') && isStaff.value) return navigateTo('/money')     // a dealer's own page
})
