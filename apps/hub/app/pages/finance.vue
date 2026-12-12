<template>
  <div class="om fo">
    <h1>Finance overview</h1>
    <p class="sub">Money position now: what dealers still owe us, what we still owe suppliers, and when each is due. Open Settlement or Payables for the detail.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div class="fot">
        <NuxtLink to="/settlement" class="card foc"><div class="muted small">Dealers owe us</div><b class="foin">{{ yen(inn.owed) }}</b><span class="muted small">{{ inn.n }} invoice{{ inn.n === 1 ? '' : 's' }} · {{ yen(inn.float) }} floating</span></NuxtLink>
        <NuxtLink to="/payables" class="card foc"><div class="muted small">We owe suppliers</div><b class="foout">{{ yen(out.owed) }}</b><span class="muted small">{{ out.n }} invoice{{ out.n === 1 ? '' : 's' }} · {{ yen(out.float) }} floating</span></NuxtLink>
        <div class="card foc"><div class="muted small">Net position</div><b :class="inn.owed - out.owed >= 0 ? 'foin' : 'foout'">{{ inn.owed - out.owed >= 0 ? '+' : '−' }}{{ yen(Math.abs(inn.owed - out.owed)) }}</b><span class="muted small">owed to us minus owed by us</span></div>
        <div class="card foc"><div class="muted small">Overdue</div><b :class="{ foout: inn.late + out.late > 0 }">{{ yen(inn.late + out.late) }}</b><span class="muted small">{{ yen(inn.late) }} from dealers · {{ yen(out.late) }} to suppliers</span></div>
      </div>
      <h2>When is it due</h2>
      <div class="card fotbl">
        <div class="forh"><span>Period</span><span class="r">Dealers pay us</span><span class="r">We pay suppliers</span><span class="r">Net</span></div>
        <div v-for="w in weeks" :key="w.key" class="forr"><span>{{ w.label }}</span><span class="r foin" data-l="Dealers pay us">{{ yen(w.in) }}</span><span class="r foout" data-l="We pay suppliers">{{ yen(w.out) }}</span><b class="r" data-l="Net" :class="w.in - w.out >= 0 ? 'foin' : 'foout'">{{ w.in - w.out >= 0 ? '+' : '−' }}{{ yen(Math.abs(w.in - w.out)) }}</b></div>
      </div>
      <p class="muted small">Amounts sent but not yet cleared in the bank (floating) are counted as still owed until Accounts match them on the Bank reconciliation page.</p>
      <div class="fol"><NuxtLink to="/settlement" class="btn ghost">Settlement</NuxtLink><NuxtLink to="/payables" class="btn ghost">Payables</NuxtLink><NuxtLink to="/reconciliation" class="btn ghost">Bank reconciliation</NuxtLink></div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const yen = (n: unknown) => '¥' + Math.round(Number(n) || 0).toLocaleString('en-US')
const loading = ref(true), err = ref('')
const orders = ref<any[]>([]), invs = ref<any[]>([])
const day0 = new Date(); day0.setHours(0, 0, 0, 0)
const diff = (d: string | null) => (d ? Math.round((new Date(d + 'T00:00:00').getTime() - day0.getTime()) / 86400000) : null)
const inn = computed(() => ({ owed: orders.value.reduce((a, o) => a + Number(o.outstanding), 0), float: orders.value.reduce((a, o) => a + Number(o.floating), 0), n: orders.value.length, late: orders.value.filter((o) => o.late_days > 0).reduce((a, o) => a + Number(o.outstanding), 0) }))
const out = computed(() => ({ owed: invs.value.reduce((a, i) => a + Number(i.owed), 0), float: invs.value.reduce((a, i) => a + Number(i.floating), 0), n: invs.value.length, late: invs.value.filter((i) => i.late_days > 0).reduce((a, i) => a + Number(i.owed), 0) }))
const weeks = computed(() => {
  const B = [{ key: 'late', label: 'Overdue', f: (n: number | null) => n !== null && n < 0 }, { key: 'w0', label: 'This week (next 7 days)', f: (n: number | null) => n !== null && n >= 0 && n <= 7 }, { key: 'w1', label: 'Next week', f: (n: number | null) => n !== null && n > 7 && n <= 14 },
    { key: 'w2', label: 'Later', f: (n: number | null) => n !== null && n > 14 }, { key: 'none', label: 'No due date', f: (n: number | null) => n === null }]
  return B.map((b) => ({ key: b.key, label: b.label, in: orders.value.filter((o) => b.f(diff(Number(o.deposit_left) > 0 && o.deposit_due ? o.deposit_due : o.balance_due || o.deposit_due || null))).reduce((a, o) => a + Number(o.outstanding), 0), out: invs.value.filter((i) => b.f(diff(i.due_date))).reduce((a, i) => a + Number(i.owed), 0) }))
})
onMounted(async () => {
  const [s, p] = await Promise.all([db.rpc('settlement_list'), db.rpc('pay_list')])
  loading.value = false
  const e = s.error || p.error
  if (e) { err.value = /pay_list/.test(e.message) ? 'Run supabase/migrations/143 to 145 in the Supabase SQL Editor first.' : e.message; return }
  orders.value = (s.data as any).orders || []
  invs.value = (((p.data as any).payees || []) as any[]).flatMap((x) => x.invoices).filter((i: any) => i.owed > 0)
})
</script>

<style scoped>
.fot { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; margin: 12px 0 }
.foc { padding: 16px; display: flex; flex-direction: column; gap: 4px; color: inherit; text-decoration: none } .foc b { font-size: 24px }
.foin { color: var(--ok, #4fc27a) } .foout { color: var(--bad, #ff5a4f) }
.fotbl { padding: 0; overflow: hidden }
.forh, .forr { display: grid; grid-template-columns: minmax(180px, 1.4fr) repeat(3, minmax(120px, 1fr)); gap: 12px; padding: 12px 18px; align-items: center }
.forh { font-size: 12px; text-transform: uppercase; color: var(--mu, #9a9a9a); border-bottom: 1px solid var(--line, #2e2e2e) } .forr { border-top: 1px solid var(--line, #262626) } .forh + .forr { border-top: 0 }
.r { text-align: right } .fol { display: flex; gap: 10px; flex-wrap: wrap; margin-top: 14px }
@media (max-width: 700px) { .forh { display: none } .forr { grid-template-columns: 1fr 1fr } .forr > span:first-child { grid-column: 1 / -1; font-weight: 700 } .forr .r { text-align: left } .forr [data-l]::before { content: attr(data-l); display: block; font-size: 11px; color: var(--mu, #9a9a9a) } }
</style>
