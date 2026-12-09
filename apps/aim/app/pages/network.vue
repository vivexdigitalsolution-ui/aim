<template>
  <div class="om">
    <h1>My network</h1>
    <p class="sub">Every dealer that signed up through you or your team, and who brought each one.</p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="loading && !d" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-if="d">
      <div class="omtiles">
        <div class="omtile"><b>{{ d.dealers.length }}</b><span>dealers</span></div>
        <div class="omtile"><b>{{ d.dealers.filter((r: any) => !r.over).length }}</b><span>still counting</span></div>
        <div class="omtile"><b>{{ d.dealers.reduce((t: number, r: any) => t + Number(r.cars), 0) }}</b><span>cars</span></div>
      </div>
      <div class="card">
        <label class="f" style="max-width: 280px">Brought in by
          <select v-model="by"><option value="">Everyone</option><option v-for="b in people" :key="b" :value="b">{{ b }}</option></select></label>
        <p v-if="!rows.length" class="muted small" style="margin-top: 12px">No dealer yet.</p>
        <div v-else class="tw" style="margin-top: 10px">
          <table class="dt"><thead><tr><th>Dealer</th><th>Brought in by</th><th>Status</th><th>Counts until</th><th class="r">Cars</th></tr></thead>
            <tbody><tr v-for="(r, i) in rows" :key="i"><td><b>{{ r.name }}</b></td><td>{{ r.mine ? 'You' : r.by }}</td><td><span class="chip" :class="r.over ? '' : 'ac'">{{ r.over ? 'Period ended' : r.stage }}</span></td><td>{{ omDay(r.until) }}</td><td class="r">{{ r.cars }}</td></tr></tbody></table>
        </div>
        <p class="muted small" style="margin-top: 10px">Only the dealer's name, status and car count. Prices, bids and costs stay private.</p>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const { d, err, loading, load } = usePartner()
const by = ref('')
const people = computed(() => [...new Set<string>((d.value?.dealers || []).map((r: any) => (r.mine ? 'You' : r.by)))])
const rows = computed(() => (d.value?.dealers || []).filter((r: any) => !by.value || (r.mine ? 'You' : r.by) === by.value))
onMounted(() => load(true))
</script>

<style scoped>
.tw { overflow-x: auto; }
.dt { width: 100%; border-collapse: collapse; }
.dt th, .dt td { text-align: left; padding: 8px 6px; border-bottom: 1px solid var(--line); font-size: 14px; }
.dt th { color: var(--mu); font-weight: 500; } .dt .r { text-align: right; }
</style>
