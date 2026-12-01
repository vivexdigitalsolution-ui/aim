<template>
  <div v-if="rows.length" class="sheetnames">
    <div class="muted small">As written on the auction sheet</div>
    <table>
      <thead><tr><th></th><th>Japanese</th><th>English</th></tr></thead>
      <tbody>
        <tr v-for="r in rows" :key="r.label"><td class="muted">{{ r.label }}</td><td lang="ja">{{ r.ja }}</td><td>{{ r.en || '—' }}</td></tr>
      </tbody>
    </table>
    <div class="muted small">Translated automatically: check the sheet itself when a word matters.</div>
  </div>
</template>

<script setup lang="ts">
// The sheet's own maker, model and grade, Japanese beside English (saved by the sheet reading), so a docket can be chosen by hand.
const props = defineProps<{ info?: any }>()
const rows = computed(() => {
  const i = props.info || {}
  const list = ([['Make', i.maker], ['Model', i.model], ['Grade', i.grade]] as [string, any][]).filter(([, v]) => v?.ja).map(([label, v]) => ({ label, ja: v.ja, en: v.en }))
  // the code is letters and digits in both
  return list.length && i.model_code ? [...list, { label: 'Model code', ja: i.model_code, en: i.model_code }] : list
})
</script>

<style scoped>
.sheetnames { margin-top: 14px; display: grid; gap: 4px; }
table { width: 100%; border-collapse: collapse; font-size: 13.5px; table-layout: fixed; }
th { text-align: left; color: var(--mu); font-weight: 600; font-size: 12px; padding: 5px 6px; border-bottom: 1px solid var(--line); }
th:first-child { width: 88px; }
td { padding: 7px 6px; border-bottom: 1px solid var(--line); vertical-align: top; overflow-wrap: anywhere; }
th:first-child, td:first-child { padding-left: 0; }
</style>
