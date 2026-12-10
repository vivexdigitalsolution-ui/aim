<template>
  <div v-if="ready" class="card md" aria-label="Money to follow up">
    <div class="mdhead"><h2>Money to follow up today</h2><NuxtLink to="/money" class="ac">Open {{ hub ? 'Sales orders' : 'Orders &amp; money' }}</NuxtLink></div>
    <div class="mdtiles">
      <NuxtLink v-for="t in tiles" :key="t.key" :to="`/money?show=${t.key}`" class="mdt" :class="{ hot: t.n && t.cls }" :data-tone="t.cls"><b>{{ t.n }}</b><span>{{ t.label }}</span></NuxtLink>
    </div>
    <p v-if="!todo.length" class="muted small" style="margin: 0">Nothing is late or due in the next days.</p>
    <NuxtLink v-for="o in todo.slice(0, 6)" :key="o.id" :to="`/money/${o.id}`" class="mdrow">
      <span><b>{{ o.no }}</b> {{ o.party }} <span class="muted">· {{ o.car }}</span><br /><span class="muted small">{{ o.next_what ? omWhat[o.next_what] + ' ' + omFmt(o.currency, o.next_amount) + (o.next_due ? ' · due ' + omDay(o.next_due) : '') : o.stage }}</span></span>
      <span class="chip" :class="o.action.cls">{{ o.action.text }}</span>
    </NuxtLink>
    <NuxtLink v-if="todo.length > 6" to="/money" class="ac small">{{ todo.length - 6 }} more</NuxtLink>
  </div>
</template>

<script setup lang="ts">
const hub = !!useRuntimeConfig().public.hub
const db = useDb()
const ready = ref(false), orders = ref<any[]>([])
const all = computed(() => orders.value.map((o) => ({ ...o, action: omAction(o) })))
const todo = computed(() => all.value.filter((o) => o.action.rank <= 4).sort((a, b) => a.action.rank - b.action.rank || b.late_days - a.late_days || String(a.next_due).localeCompare(String(b.next_due))))
const tiles = computed(() => [
  { key: 'late', label: 'Late', cls: 'bad', n: all.value.filter((o) => o.late_days > 0).length },
  { key: 'near', label: 'Due soon', cls: 'warn', n: all.value.filter((o) => o.status === 'open' && o.near && !o.late_days).length },
  { key: 'confirm', label: 'Money to check', cls: 'warn', n: all.value.filter((o) => o.waiting_n > 0).length },
  { key: 'refund', label: 'Refunds due', cls: 'bad', n: all.value.filter((o) => o.refund_due > 0).length },
  { key: 'invoice', label: 'Invoices to issue', cls: 'warn', n: all.value.filter((o) => o.stage === 'Invoice to issue').length },
])
onMounted(async () => { const { data, error } = await db.rpc('money_list'); if (!error && data) { orders.value = (data as any).orders; ready.value = true } })
</script>

<style scoped>
.md { display: grid; gap: 10px; margin-bottom: 14px; }
.mdhead { display: flex; justify-content: space-between; gap: 10px; flex-wrap: wrap; align-items: center; }
.mdhead h2 { margin: 0; }
.mdtiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(110px, 1fr)); gap: 8px; }
.mdt { border: 1px solid var(--line); border-radius: 12px; padding: 10px 12px; display: grid; text-decoration: none; color: inherit; min-height: 64px; }
.mdt b { font-size: 22px; } .mdt span { font-size: 12px; color: var(--mu); }
.mdt.hot[data-tone='bad'] { border-color: var(--bad); } .mdt.hot[data-tone='bad'] b { color: var(--bad); }
.mdt.hot[data-tone='warn'] { border-color: var(--warn); } .mdt.hot[data-tone='warn'] b { color: var(--warn); }
.mdrow { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap; border-top: 1px solid var(--line); padding-top: 10px; text-decoration: none; color: inherit; min-height: 44px; }
.mdrow > span:first-child { min-width: 0; overflow-wrap: anywhere; }
</style>
