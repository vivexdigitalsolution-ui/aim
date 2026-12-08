// The hub is for staff and admin only. This keeps others off the screens; the database enforces what each person may read and change.
export default defineNuxtRouteMiddleware(async (to) => {
  const { init, user, profile, isStaff, isJapan, signOut } = useAuth()
  if (to.path === '/reset') return       // the e-mail link to choose a new password
  await init()
  if (!user.value) return to.path === '/login' ? undefined : navigateTo({ path: '/login', query: to.fullPath === '/' ? {} : { next: to.fullPath } })
  // a dealer, a buyer or nobody we know: signed out of the hub at once
  if (!isStaff.value && !isJapan.value) { await signOut(); return navigateTo({ path: '/login', query: { staff: '1' } }, { replace: true }) }
  if (profile.value?.status !== 'active') return to.path === '/pending' ? undefined : navigateTo('/pending')
  // the second step: type the code, or set up a phone first when it is required
  const step = await useTwoStep().check(user.value.id)
  if (step !== 'ok') return to.path === '/two-step' ? undefined : navigateTo({ path: '/two-step', query: to.fullPath === '/' || to.path === '/login' ? {} : { next: to.fullPath } })
  if (to.path === '/two-step' && to.query.setup !== '1') return navigateTo('/')
  // the screens this person may open (an admin may open all); the database applies the same list
  const acc = useAccess()
  await acc.load()
  if (to.path === '/login' || to.path === '/pending') return navigateTo(acc.first() || '/')
  if (!acc.canPath(to.path)) { const f = acc.first(); return navigateTo(to.path === '/' && f ? f : '/no-access', { replace: true }) }
})
