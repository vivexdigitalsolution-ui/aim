// A screen that is switched off has no way in: every link to it, anywhere on any page, is hidden.
export default defineNuxtPlugin(() => {
  const { closed } = useAimAccess()
  useHead(computed(() => {
    const paths = AIM_SCREENS.filter((s) => closed.value.includes(s.key)).flatMap((s) => s.paths)
    const css = paths.map((p) => `a[href="${p}"],a[href^="${p}/"],a[href^="${p}?"]`).join(',')
    return { style: css ? [{ key: 'aim-closed', innerHTML: `${css}{display:none!important}` }] : [] }
  }))
})
