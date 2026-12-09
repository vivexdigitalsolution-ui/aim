<template>
  <div class="om">
    <h1>Earnings</h1>
    <p class="sub">{{ d?.under ? `Your dealers' commission is paid to ${d.under}, who shares it with you.` : `Commission on cars your dealers buy: ${commRM(d?.fee)} each, delivered and paid within ${d?.months ?? 2} months of their sign-up.` }}</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading && !d" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-if="d && !d.under">
      <div class="omtiles">
        <div class="omtile"><b>{{ commRM(sum(['waiting'])) }}</b><span>not earned yet</span></div>
        <div class="omtile" data-tone="warn"><b>{{ commRM(sum(['earned', 'approved'])) }}</b><span>earned, to be paid</span></div>
        <div class="omtile"><b>{{ commRM(sum(['paid', 'taken back'])) }}</b><span>paid</span></div>
      </div>
      <div class="card" aria-label="By month">
        <h2>By month</h2>
        <p v-if="!months.length" class="muted small">Nothing earned yet.</p>
        <div v-else class="tw"><table class="dt"><thead><tr><th>Month</th><th class="r">Cars</th><th class="r">RM</th><th>Paid</th></tr></thead>
          <tbody><tr v-for="m in months" :key="m.key"><td>{{ m.key }}</td><td class="r">{{ m.cars }}</td><td class="r">{{ commRM(m.amount) }}</td><td><span class="chip" :class="m.paid ? 'ok' : 'warn'">{{ m.paid ? 'Paid' : 'Not yet' }}</span></td></tr></tbody></table></div>
      </div>
      <div class="card" aria-label="Each car">
        <h2>Each car</h2>
        <p v-if="!lines.length" class="muted small">No car yet.</p>
        <div v-for="(l, i) in lines" :key="i" class="omline"><span>{{ l.car }}<br /><span class="muted small"><template v-if="l.earned_on">earned {{ omDay(l.earned_on) }}</template><template v-if="l.paid_on"> · paid {{ omDay(l.paid_on) }}</template></span></span>
          <span class="omrow"><span class="chip" :class="commState[l.state]?.cls">{{ commState[l.state]?.label || l.state }}</span><b>{{ commRM(l.amount) }}</b></span></div>
      </div>
      <div v-if="d.earnings?.payments?.length" class="card" aria-label="Payments">
        <h2>Payments we made</h2>
        <div v-for="(p, i) in d.earnings.payments" :key="i" class="omline"><span>{{ omDay(p.paid_on) }}<span v-if="p.bank_ref" class="muted small"> · {{ p.bank_ref }}</span></span><b>{{ commRM(p.amount) }}</b></div>
      </div>
    </template>
    <p v-else-if="d" class="card">Nothing to show here: your dealers' commission goes to {{ d.under }}. Your dealers are on the Home screen.</p>
  </div>
</template>

<script setup lang="ts">
const { d, err, loading, load, lines, sum } = usePartner()
const months = computed(() => {
  const m: Record<string, { key: string; cars: number; amount: number; paid: boolean }> = {}
  for (const l of lines.value) {
    if (!l.earned_on) continue
    const k = String(l.earned_on).slice(0, 7); const x = (m[k] ||= { key: k, cars: 0, amount: 0, paid: true })
    x.cars++; x.amount += Number(l.amount); if (l.state !== 'paid') x.paid = false
  }
  return Object.values(m).sort((a, b) => b.key.localeCompare(a.key))
})
onMounted(() => load(true))
</script>

<style scoped>
.tw { overflow-x: auto; }
.dt { width: 100%; border-collapse: collapse; }
.dt th, .dt td { text-align: left; padding: 8px 6px; border-bottom: 1px solid var(--line); font-size: 14px; }
.dt th { color: var(--mu); font-weight: 500; } .dt .r { text-align: right; }
</style>
