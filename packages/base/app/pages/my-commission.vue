<template>
  <div class="om">
    <h1>My commission</h1>
    <p class="sub">Only your own. You are paid by bank transfer after an admin approves.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else-if="d">
      <p v-if="!d.known" class="card muted">Your sign-in is not linked to a commission name yet. An admin links it under Commission setup, People.</p>
      <template v-else>
        <div class="omtiles">
          <div class="omtile"><b>{{ commRM(sum(['waiting'])) }}</b><span>not earned yet</span></div>
          <div class="omtile" data-tone="warn"><b>{{ commRM(sum(['earned', 'approved'])) }}</b><span>earned, to be paid</span></div>
          <div class="omtile"><b>{{ commRM(sum(['paid', 'taken back'])) }}</b><span>paid</span></div>
          <div v-if="sum(['to take back'])" class="omtile" data-tone="bad"><b>{{ commRM(sum(['to take back'])) }}</b><span>to come off your next payment</span></div>
        </div>
        <p v-if="!d.lines.length" class="card muted">No commission yet.</p>
        <div v-else class="card" aria-label="Lines">
          <div v-for="(l, i) in d.lines" :key="i" class="omline">
            <span><b><template v-if="l.order_no">{{ l.order_no }} </template>{{ l.car }}</b><br /><span class="muted small">{{ l.role }}<template v-if="l.earned_on"> · earned {{ omDay(l.earned_on) }}</template><template v-if="l.paid_on"> · paid {{ omDay(l.paid_on) }}</template></span></span>
            <span class="omrow"><span class="chip" :class="commState[l.state]?.cls">{{ l.state === 'earned' ? 'Waiting for approval' : commState[l.state]?.label }}</span><b>{{ commRM(l.amount) }}</b></span>
          </div>
        </div>
        <div v-if="d.payments.length" class="card" aria-label="Payments to you">
          <h2>Payments to you</h2>
          <div v-for="(p, i) in d.payments" :key="i" class="omline"><span>{{ omDay(p.paid_on) }} <span class="muted small">ref {{ p.bank_ref }}<template v-if="Number(p.taken_back)"> · {{ commRM(p.taken_back) }} taken off for cancelled orders</template></span></span><b>{{ commRM(p.amount) }}</b></div>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const d = ref<any>(null), loading = ref(true), err = ref('')
const sum = (states: string[]) => (d.value?.lines || []).filter((l: any) => states.includes(l.state)).reduce((t: number, l: any) => t + Number(l.amount), 0)
onMounted(async () => {
  try { const { data, error } = await db.rpc('comm_mine'); if (error) throw error; d.value = data }
  catch (e: any) { err.value = commMissing(e) ? 'Commission is not switched on yet.' : e.message } finally { loading.value = false }
})
</script>
