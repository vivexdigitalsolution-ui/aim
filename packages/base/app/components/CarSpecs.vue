<template>
  <!-- the car's facts as tiles, then its equipment as tags -->
  <div class="cspec">
    <div class="cspec-grid">
      <div v-for="r in specs" :key="r[0]" class="cspec-tile"><span>{{ r[0] }}</span><b>{{ r[1] }}</b></div>
    </div>
    <div v-if="tags.length" class="cspec-eq"><span class="cspec-lbl">Equipment</span><em v-for="t in tags" :key="t">{{ t }}</em></div>
    <div v-if="features?.length" class="cspec-eq"><span class="cspec-lbl">On this car</span><em v-for="f in features" :key="f.key" :title="f.evidence || ''">{{ f.label }}</em></div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ specs: [string, string | null][]; equipment?: string | null; features?: { key: string; label: string; evidence?: string | null }[] }>()
const tags = computed(() => [...new Set(String(props.equipment || '').split(/[,、]+/).map((t) => t.trim()).filter(Boolean))])
</script>

<style scoped>
.cspec { container-type: inline-size; margin-top: 16px; padding-top: 14px; border-top: 1px solid var(--line); }
.cspec-grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 8px; }
.cspec-tile { background: var(--s2); border-radius: 12px; padding: 8px 10px; min-width: 0; }
.cspec-tile span { display: block; font-size: 11px; text-transform: uppercase; letter-spacing: .06em; color: var(--mu); }
.cspec-tile b { font-size: 15px; overflow-wrap: anywhere; }
.cspec-eq { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; margin-top: 12px; }
.cspec-lbl { font-size: 11.5px; text-transform: uppercase; letter-spacing: .06em; color: var(--mu); margin-right: 4px; }
.cspec-eq em { font-style: normal; border: 1px solid var(--line); border-radius: 8px; padding: 3px 10px; font-size: 12.5px; }
@container (max-width: 520px) { .cspec-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
@container (max-width: 380px) { .cspec-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
</style>
