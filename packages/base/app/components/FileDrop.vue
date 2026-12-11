<template>
  <div class="fdrop" :class="{ over, off: disabled }" @dragover.prevent="over = !disabled" @dragleave.prevent="over = false" @drop.prevent="onDrop">
    <input ref="el" v-bind="$attrs" type="file" :accept="accept" :multiple="multiple" :disabled="disabled" @change="onChange" />
    <span class="fdtxt">
      <b v-if="name" class="fdname">✓ {{ name }}</b>
      <template v-else>{{ multiple ? 'Drag files here, or click to choose' : 'Drag a file here, or click to choose' }}</template>
      <span v-if="name" class="fdhint">Drag another here, or click, to replace</span>
    </span>
    <button v-if="name && clearable" type="button" class="fdx" aria-label="Remove the chosen file" @click.prevent.stop="clear">×</button>
  </div>
</template>

<script setup lang="ts">
// A file picker you can also drop a file on. Works like a plain file input: an @change handler reads event.target.files as before.
// Use v-model (a File) when the page keeps the chosen file itself, so the name shows and a reset clears it.
defineOptions({ inheritAttrs: false })
const props = defineProps<{ accept?: string; multiple?: boolean; disabled?: boolean; modelValue?: File | null; clearable?: boolean }>()
const emit = defineEmits<{ 'update:modelValue': [File | null] }>()
const el = ref<HTMLInputElement | null>(null), over = ref(false)
const name = computed(() => props.modelValue?.name || '')
function onChange(e: Event) { const f = (e.target as HTMLInputElement).files?.[0] || null; emit('update:modelValue', f) }
function onDrop(e: DragEvent) {
  over.value = false
  const list = e.dataTransfer?.files
  if (props.disabled || !list?.length || !el.value) return
  const ok = (props.accept || '').split(',').map((x) => x.trim()).filter(Boolean)
  const fits = (f: File) => !ok.length || ok.some((a) => (a.endsWith('/*') ? f.type.startsWith(a.slice(0, -1)) : a === f.type || (a.startsWith('.') && f.name.toLowerCase().endsWith(a))))
  const dt = new DataTransfer()
  for (const f of [...list].filter(fits).slice(0, props.multiple ? 200 : 1)) dt.items.add(f)
  if (!dt.files.length) return
  el.value.files = dt.files
  el.value.dispatchEvent(new Event('change', { bubbles: true }))
}
function clear() { if (el.value) el.value.value = ''; emit('update:modelValue', null) }
watch(() => props.modelValue, (v) => { if (!v && el.value) el.value.value = '' })
</script>

<style scoped>
.fdrop { position: relative; display: flex; align-items: center; justify-content: center; gap: 8px; min-height: 64px; padding: 10px 14px; text-align: center; border: 2px dashed var(--line); border-radius: 12px; color: var(--mu); cursor: pointer; transition: border-color .15s, background .15s; font-size: 14px; }
.fdrop:hover, .fdrop.over { border-color: var(--ac); background: var(--acbg, #2a1a12); color: var(--tx); }
.fdrop.off { opacity: .55; cursor: default; pointer-events: none; }
.fdrop input { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0; cursor: pointer; font-size: 0; }
.fdtxt { display: grid; gap: 2px; min-width: 0; pointer-events: none; }
.fdname { color: var(--ok); overflow-wrap: anywhere; }
.fdhint { font-size: 12px; color: var(--mu); }
.fdx { position: relative; z-index: 1; background: none; border: 0; color: var(--mu); font-size: 20px; cursor: pointer; padding: 0 4px; }
.fdx:hover { color: var(--bad); }
</style>
