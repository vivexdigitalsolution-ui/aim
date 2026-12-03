<template>
  <span class="omin" :class="{ pre: !!pre, suf: !!suf, wide: (pre || '').length > 1 }">
    <i v-if="pre">{{ pre }}</i>
    <NumInput v-bind="$attrs" :model-value="asNumber" decimal @update:model-value="model = $event ?? ''" />
    <i v-if="suf" class="end">{{ suf }}</i>
  </span>
</template>

<script setup lang="ts">
// A number box with its currency (or %) shown inside it. Thousands commas appear while typing; no up / down arrows.
defineOptions({ inheritAttrs: false })
defineProps<{ pre?: string; suf?: string }>()
const model = defineModel<any>()
const asNumber = computed(() => (model.value === '' || model.value == null || Number.isNaN(Number(model.value)) ? null : Number(model.value)))
</script>
