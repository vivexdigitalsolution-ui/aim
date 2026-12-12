<template>
  <a :href="to" class="backlink" @click.prevent="go"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m14.500 5-7 7 7 7" /></svg><template v-if="from">{{ from }}</template><slot v-else /></a>
</template>

<script setup lang="ts">
// "‹ All cars": goes back to the page you came from (filters and all), and says so: coming from a car file it reads "Car file", from the
// sales orders it reads "Sales orders". A page opened from a link or a bookmark goes to `to` and keeps the label it was given.
const props = defineProps<{ to: string }>()
const router = useRouter()
const came = ref<string | null>(null)
onMounted(() => { const b = (window.history.state as any)?.back; came.value = typeof b === 'string' ? b : null })

/** The page a path belongs to, in words. Unknown paths give nothing, and the given label stays. */
function nameOf(path: string): string | null {
  const p = path.split('?')[0]!.replace(/\/+$/, '') || '/'
  const exact: Record<string, string> = {
    '/': 'Home', '/alerts': 'Alerts', '/car-progress': 'Car progress', '/japan/port': 'Port', '/japan/cash': 'Cash flow', '/japan/refunds': 'Refunds', '/japan/estimate': 'Export estimate', '/japan/ports': 'Ports & shippers',
    '/japan/rates': 'Export rates', '/japan/boss': 'Boss view', '/stock': 'Stock', '/sales-orders': 'Sales orders', '/settlement': 'Settlement', '/reconciliation': 'Bank reconciliation', '/bid-buy': 'Bid & Buy',
    '/reserve': 'Reserve', '/requests': 'Sourcing requests', '/aps': 'AP holders', '/costing': 'Order costing', '/commission': 'Commission payouts', '/company': 'Company profile', '/orders': 'My orders', '/payments': 'Payments',
  }
  if (exact[p]) return exact[p]!
  if (p.startsWith('/japan/port/')) return 'Port page'
  if (/^\/japan\/[^/]+$/.test(p)) return 'Car file'
  if (p.startsWith('/money/')) return 'Invoice'
  if (p.startsWith('/settlement/')) return 'Settlement'
  if (p.startsWith('/reconciliation/')) return 'Bank reconciliation'
  return null
}
const from = computed(() => (came.value ? nameOf(came.value) : null))
function go() { if (import.meta.client && (window.history.state as any)?.back) router.back(); else navigateTo(props.to) }
</script>

<style scoped>
.backlink { display: inline-flex; align-items: center; gap: 2px; font-size: 14px; font-weight: 600; padding: 4px 10px 4px 2px; border-radius: 8px; color: var(--ac); text-decoration: none; margin-bottom: 6px; }
.backlink:hover { background: var(--acbg, rgba(255, 255, 255, .06)); }
.backlink svg { width: 22px; height: 22px; }
</style>
