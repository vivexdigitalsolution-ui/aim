// While a dealer has the app open: every minute, and when they come back to the tab, make sure this device is still the
// working one. If the account moved to another device, or was suspended, show that page.
export default defineNuxtPlugin((nuxtApp) => {
  nuxtApp.hook('app:mounted', () => {
    const run = () => nuxtApp.runWithContext(async () => {
      const { user, profile, checkDevice } = useAuth()
      const { state } = useDeviceLock()
      if (document.visibilityState !== 'visible' || !user.value || profile.value?.role !== 'ap_holder' || profile.value.status !== 'active') return
      if (useRoute().path === '/verify') return
      await quietly(() => checkDevice())
      if (state.value === 'verify') await navigateTo('/verify')
      else if (state.value === 'suspended') await navigateTo('/pending')
    })
    setInterval(run, 60_000)
    document.addEventListener('visibilitychange', run)
  })
})
