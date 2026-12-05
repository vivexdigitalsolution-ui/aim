<template>
  <!-- the CIF / agent fee on a price estimate: filled with the standard figure for this person, and theirs to type over -->
  <span class="ciff">
    <span class="box"><span class="sy">¥</span><NumInput :model-value="box" :aria-label="label + ' in yen'" @update:model-value="typed" @focusout="refill" /></span>
    <span class="hint">{{ modelValue != null ? 'typed by you, this car only' : source }}<button v-if="modelValue != null" type="button" class="back" @click="emit('update:modelValue', null)">Use standard</button></span>
  </span>
</template>

<script setup lang="ts">
const props = defineProps<{ modelValue: number | null; standard: number | null; label: string; carFee?: number | null }>()      // carFee: the figure before a One price extra
const emit = defineEmits<{ 'update:modelValue': [value: number | null] }>()
const fees = useFeeTable()
const source = computed(() => {
  if (fees.own.value) return 'from your own table'
  const base = props.carFee ?? props.standard
  if (fees.confirmed.value == null || base !== fees.confirmed.value) return 'standard table'
  return props.standard === base ? 'confirmed for you' : 'confirmed for you, with the One price extra'
})
const box = ref<number | null>(props.modelValue ?? props.standard)
function typed(v: number | null) { box.value = v; emit('update:modelValue', v == null || v === props.standard ? null : v) }
const refill = () => { if (box.value == null) box.value = props.standard }      // left empty: the standard figure again
watch(() => [props.modelValue, props.standard] as const, ([o, s], [po, ps]) => {
  if (o != null) box.value = o
  else if (s !== ps || (po != null && box.value != null)) box.value = s
})
</script>

<style scoped>
.ciff { display: grid; gap: 3px; justify-items: start; margin-top: 4px; }
.box { position: relative; display: inline-block; width: 140px; }
.box .sy { position: absolute; left: 9px; top: 50%; transform: translateY(-50%); color: var(--mu); pointer-events: none; z-index: 1; }
.box input { width: 100%; box-sizing: border-box; height: 34px; padding: 0 9px 0 26px; text-align: right; }
.hint { font-size: 11.5px; color: var(--mu); white-space: normal; }
.back { border: 0; background: none; color: var(--ac); cursor: pointer; font-size: 11.5px; padding: 0 0 0 8px; }
</style>
