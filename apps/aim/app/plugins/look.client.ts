// Puts the look of the signed-in version (or of the address the visitor came from) on the page: assets/partner.css applies under it.
export default defineNuxtPlugin(() => {
  const { look, isPartner } = useLook()
  watch(look, (v) => { document.documentElement.dataset.look = v }, { immediate: true })
  useHead(computed(() => (isPartner.value ? { title: 'PAW-J Partner', meta: [{ name: 'theme-color', content: '#ffffff' }] } : {})))
})
