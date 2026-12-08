import { gsap } from 'gsap'

// The sliding highlight of the side menu, for any list: the leading edge moves first, the trailing edge catches up.
// host: the element the pill sits in (position: relative). active: selector of the item that is on now.
export function useSlidePill(host: Ref<HTMLElement | undefined | null>, pill: Ref<HTMLElement | undefined | null>, active: string, vertical: boolean, source: () => unknown) {
  const st = { a: 0, b: 0, ready: false }
  const target = () => {
    const el = host.value?.querySelector(active) as HTMLElement | null
    if (!el) return null
    return vertical ? { a: el.offsetTop, b: el.offsetTop + el.offsetHeight } : { a: el.offsetLeft, b: el.offsetLeft + el.offsetWidth }
  }
  const paint = () => {
    const p = pill.value; if (!p) return
    if (vertical) { p.style.top = st.a + 'px'; p.style.height = st.b - st.a + 'px' } else { p.style.left = st.a + 'px'; p.style.width = st.b - st.a + 'px' }
  }
  function move(animate: boolean) {
    const t = target(), p = pill.value
    if (!t || !p) { if (p) p.style.opacity = '0'; return }
    p.style.opacity = '1'
    if (!animate || !st.ready) { gsap.killTweensOf(st); st.a = t.a; st.b = t.b; st.ready = true; paint(); return }
    const fwd = t.a > st.a, lead = fwd ? 'b' : 'a', trail = fwd ? 'a' : 'b'
    gsap.killTweensOf(st)
    gsap.to(st, { [lead]: t[lead as 'a' | 'b'], duration: 0.36, ease: 'power3.out', onUpdate: paint })
    gsap.to(st, { [trail]: t[trail as 'a' | 'b'], duration: 0.55, ease: 'power3.inOut', onUpdate: paint })
  }
  const onResize = () => move(false)
  onMounted(() => { nextTick(() => move(false)); window.addEventListener('resize', onResize) })
  onBeforeUnmount(() => window.removeEventListener('resize', onResize))
  watch(source, () => nextTick(() => move(true)))
  watch([host, pill], () => nextTick(() => move(false)))
  return { move }
}
