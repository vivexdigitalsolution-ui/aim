// The hub is for staff and admin only. This keeps others off the screens; the database enforces what each person may read and change.
export default defineNuxtRouteMiddleware(async (to) => {
  const { init, user, profile, isStaff, signOut } = useAuth()
  if (to.path === '/reset') return       // the e-mail link to choose a new password
  await init()
  if (!user.value) return to.path === '/login' ? undefined : navigateTo({ path: '/login', query: to.fullPath === '/' ? {} : { next: to.fullPath } })
  // a dealer, a buyer or nobody we know: signed out of the hub at once
  if (!isStaff.value) { await signOut(); return navigateTo({ path: '/login', query: { staff: '1' } }, { replace: true }) }
  if (profile.value?.status !== 'active') return to.path === '/pending' ? undefined : navigateTo('/pending')
  if (to.path === '/login' || to.path === '/pending') return navigateTo('/')
})
