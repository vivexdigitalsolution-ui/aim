<template>
  <!-- the import price in two sides, Japan and Malaysia, then the total. Every RM sits in one column so the lines line up. -->
  <div class="ibk">
    <div class="ibk-side ibk-jp">
      <div class="ibk-tag">JAPAN</div>
      <div class="ibk-rows">
        <div class="ibk-row ibk-yen">
          <div class="ibk-nm">Car price<small v-if="carNote">{{ carNote }}</small></div>
          <div class="ibk-in">
            <span v-if="!carFixed" class="ibk-box"><i>¥</i><NumInput :model-value="carJpy" :disabled="carLocked" aria-label="Car price in yen" @update:model-value="emit('update:carJpy', $event)" /></span>
            <span v-else class="ibk-plain">{{ carJpy ? '¥' + Math.round(carJpy).toLocaleString('en-US') : '' }}</span>
          </div>
          <div class="ibk-amt"><i>RM</i><span>{{ amt(carMyr) }}</span></div>
        </div>
        <div class="ibk-row ibk-yen ibk-cif">
          <div class="ibk-nm">CIF<small v-if="cifIncluded">Already in the car price</small></div>
          <CifField v-if="!cifIncluded" class="ibk-ciff" :model-value="cif ?? null" :standard="cifStandard ?? null" :car-fee="cifCarFee" label="CIF" @update:model-value="emit('update:cif', $event)" />
          <div class="ibk-amt"><i>RM</i><span>{{ amt(cifMyr) }}</span></div>
        </div>
        <div class="ibk-row ibk-yen">
          <div class="ibk-nm">Inland Charge<small>For far location</small></div>
          <div class="ibk-in">
            <span v-if="!farFixed" class="ibk-box"><i>¥</i><NumInput :model-value="far" aria-label="Inland charge in Japan, in yen" @update:model-value="emit('update:far', $event)" /></span>
            <span v-else class="ibk-plain">¥{{ Math.round(far || 0).toLocaleString('en-US') }}</span>
          </div>
          <div class="ibk-amt"><i>RM</i><span>{{ amt(farMyr) }}</span></div>
        </div>
        <div class="ibk-row ibk-sub"><div class="ibk-nm">Japan total</div><div class="ibk-amt"><i>RM</i><span>{{ amt(japan) }}</span></div></div>
      </div>
    </div>

    <div class="ibk-side ibk-my">
      <div class="ibk-tag">MALAYSIA</div>
      <div class="ibk-rows">
        <div class="ibk-row"><div class="ibk-nm">Customs duty<small v-if="dutyNote">{{ dutyNote }}</small></div><div class="ibk-amt"><i>RM</i><span>{{ amt(dutyMyr) }}</span></div></div>
        <div v-for="f in fees" :key="f.key" class="ibk-row">
          <div class="ibk-nm">{{ f.label }}</div>
          <div v-if="!feesFixed" class="ibk-amt ibk-ed"><span class="ibk-box"><i>RM</i><NumInput :model-value="f.value" :aria-label="f.label + ' in RM'" @update:model-value="feeTyped(f.key, $event)" /></span></div>
          <div v-else class="ibk-amt"><i>RM</i><span>{{ amt(f.value || 0) }}</span></div>
        </div>
        <div class="ibk-row ibk-sub"><div class="ibk-nm">Malaysia total</div><div class="ibk-amt"><i>RM</i><span>{{ amt(malaysia) }}</span></div></div>
      </div>
    </div>

    <div class="ibk-side ibk-tot">
      <div class="ibk-tag">TOTAL</div>
      <div class="ibk-rows">
        <div class="ibk-row ibk-main"><div class="ibk-nm">{{ totalName || 'Import price' }}<small>Japan + Malaysia</small></div><div class="ibk-amt"><i>RM</i><span>{{ amt(total) }}</span></div></div>
        <div v-for="x in extra || []" :key="x.label" class="ibk-row">
          <div class="ibk-nm">{{ x.label }}</div>
          <div class="ibk-amt" :class="x.tone"><i>RM</i><span>{{ x.value != null && x.value < 0 ? '-' : '' }}{{ amt(x.value) }}</span></div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{
  carJpy: number | null; carMyr: number | null; carNote?: string; carLocked?: boolean; carFixed?: boolean      // carFixed: shown as text (a calculator result)
  cif?: number | null; cifStandard?: number | null; cifCarFee?: number | null; cifMyr: number | null; cifIncluded?: boolean
  far: number | null; farMyr: number; farFixed?: boolean
  dutyMyr: number | null; dutyNote?: string
  inlandName?: string; port: number | null; inland: number | null; apFee: number | null; feesFixed?: boolean
  total: number | null; totalName?: string
  extra?: { label: string; value: number | null; tone?: string }[]      // rows under the total: market price, margin
}>()
const emit = defineEmits<{
  'update:carJpy': [v: number | null]; 'update:cif': [v: number | null]; 'update:far': [v: number | null]
  'update:port': [v: number | null]; 'update:inland': [v: number | null]; 'update:apFee': [v: number | null]
}>()
const amt = (n: number | null | undefined) => (n == null ? '–' : Math.abs(Math.round(n)).toLocaleString('en-US'))
const fees = computed(() => [{ key: 'port' as const, label: 'Port clearance', value: props.port }, { key: 'inland' as const, label: props.inlandName || 'Inland transfer', value: props.inland }, { key: 'apFee' as const, label: 'AP fee', value: props.apFee }])
function feeTyped(key: 'port' | 'inland' | 'apFee', v: number | null) {
  if (key === 'port') emit('update:port', v); else if (key === 'inland') emit('update:inland', v); else emit('update:apFee', v)
}
// whole RM on every line, so each side adds up and the two sides add up to the total
const japan = computed(() => (props.carMyr == null ? null : props.carMyr + (props.cifMyr || 0) + props.farMyr))
const malaysia = computed(() => (props.total == null || japan.value == null ? null : props.total - japan.value))
</script>

<style scoped>
.ibk { container-type: inline-size; --ibk-jp: #ff7a6b; --ibk-my: #6ea8ff; margin-top: 10px; }
:global(html[data-look='partner'] .ibk) { --ibk-jp: #c0392b; --ibk-my: #1f5fa8; }
.ibk-side { display: grid; grid-template-columns: 34px minmax(0, 1fr); border: 1px solid var(--line); border-radius: 14px; overflow: hidden; margin-top: 10px; }
.ibk-tag { writing-mode: vertical-rl; transform: rotate(180deg); text-align: center; font-weight: 800; letter-spacing: .24em; font-size: 12px; display: grid; place-items: center; }
.ibk-jp .ibk-tag { background: color-mix(in srgb, var(--ibk-jp) 18%, transparent); color: var(--ibk-jp); }
.ibk-my .ibk-tag { background: color-mix(in srgb, var(--ibk-my) 18%, transparent); color: var(--ibk-my); }
.ibk-tot { border-color: var(--ac); }
.ibk-tot .ibk-tag { background: var(--ac); color: var(--onac, #1a0b05); }
.ibk-row { display: grid; grid-template-columns: minmax(0, 1fr) 140px 120px; grid-template-areas: 'nm in amt'; column-gap: 8px; align-items: center; padding: 8px 12px; border-top: 1px solid var(--line); min-height: 58px; }
.ibk-row:first-child { border-top: 0; }
.ibk-main { min-height: 80px; }
.ibk-nm { grid-area: nm; font-weight: 600; min-width: 0; }
.ibk-nm small { display: block; color: var(--mu); font-weight: 400; font-size: 12px; }
.ibk-in { grid-area: in; }
.ibk-sub { background: var(--s2); } .ibk-sub .ibk-nm { color: var(--mu); }
/* the amount column: RM at the left, the figure at the right */
.ibk-amt { grid-area: amt; display: flex; justify-content: space-between; align-items: center; padding-left: 10px; font-size: 17px; font-weight: 700; white-space: nowrap; font-variant-numeric: tabular-nums; }
.ibk-amt i, .ibk-box i { font-style: normal; font-size: 12px; color: var(--mu); }
.ibk-ed { display: block; padding-left: 0; margin-right: -1px; }
.ibk-box { display: block; position: relative; }
.ibk-box i { position: absolute; left: 10px; top: 50%; transform: translateY(-50%); pointer-events: none; z-index: 1; }
.ibk-box :deep(input) { width: 100%; box-sizing: border-box; text-align: right; padding: 0 10px 0 28px; }
.ibk-ed .ibk-box :deep(input) { padding-right: 0; font-size: 17px; font-weight: 700; }
.ibk-ed .ibk-box i { font-weight: 700; }
.ibk-plain { display: block; text-align: right; padding-right: 10px; color: var(--mu); }
/* the CIF box and the line that says where its figure comes from sit in two places of the row */
.ibk-row :deep(.ibk-ciff) { display: contents; }
.ibk-cif { grid-template-areas: 'nm in amt' 'hint in amt'; grid-template-rows: auto auto; align-content: center; }
.ibk-row :deep(.ibk-ciff .box) { grid-area: in; width: 100%; }
.ibk-row :deep(.ibk-ciff .box input) { height: auto; }
.ibk-row :deep(.ibk-ciff .hint) { grid-area: hint; }
.up { color: #3ecf8e; } .down { color: #ff6b6b; }
.up i, .down i { color: inherit; }
/* a line with no box of its own lets its words use that room */
@container (min-width: 381px) { .ibk-row:not(.ibk-cif):not(:has(.ibk-in)) { grid-template-areas: 'nm nm amt'; } }
/* a laptop column: the same layout with tighter columns */
@container (min-width: 381px) and (max-width: 500px) { .ibk-row { grid-template-columns: minmax(0, 1fr) 116px 106px; column-gap: 6px; padding: 8px 10px; } .ibk-row :deep(.ibk-ciff .box input) { padding-left: 22px; } }
/* a narrow card (phone): the yen boxes go under their line, the figures stay in one column */
@container (max-width: 380px) {
  .ibk-side { grid-template-columns: 26px minmax(0, 1fr); }
  .ibk-row { grid-template-columns: minmax(0, 1fr) 112px; grid-template-areas: 'nm amt'; padding: 8px 10px; }
  .ibk-yen { grid-template-areas: 'nm amt' 'in in'; row-gap: 6px; }
  .ibk-cif { grid-template-areas: 'nm amt' 'hint amt' 'in in'; }
  .ibk-in:has(.ibk-plain:empty) { display: none; }
}
</style>
