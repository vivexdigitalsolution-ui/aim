<template>
  <div class="periods">
    <div class="muted small">Sales from the last</div>
    <div class="row" role="group" aria-label="How far back the sales go">
      <button v-for="n in MONTHS" :key="n" type="button" :class="{ on: months === n }" :aria-pressed="months === n" :disabled="!periods[n]"
        :title="periods[n] ? periods[n]!.sales + ' sale(s) used' : 'No matching sale in this period'" @click="emit('choose', n)">
        <b>{{ n }} month{{ n > 1 ? 's' : '' }}</b><small>{{ periods[n] ? periods[n]!.sales + ' sale' + (periods[n]!.sales === 1 ? '' : 's') : 'no sale' }}</small>
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
// How far back the recommended price looks. The database works each period out (recommended_bid_periods, migration 67).
defineProps<{ periods: Record<string, { sales: number } | null>; months?: number | null }>()
const emit = defineEmits<{ (e: 'choose', months: number): void }>()
const MONTHS = [1, 2, 3, 4]
</script>

<style scoped>
.periods { margin-top: 10px; }
.row { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 0; margin-top: 4px; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
button { background: transparent; border: 0; color: inherit; padding: 6px 2px; cursor: pointer; display: grid; gap: 1px; justify-items: center; line-height: 1.2; }
button + button { border-left: 1px solid var(--line); }
button b { font-size: 12.5px; white-space: nowrap; } button small { font-size: 11px; opacity: .75; }
button.on { box-shadow: inset 0 -3px 0 var(--ac); background: var(--s2); }
button:disabled { opacity: .45; cursor: default; }
</style>
