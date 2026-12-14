<template>
  <div v-if="box" class="askover" @click.self="cancel" @keydown.esc.stop="cancel" @keydown.tab="keepInside">
    <form ref="form" class="askbox" role="alertdialog" aria-modal="true" aria-labelledby="asktitle" aria-describedby="askmsg" novalidate @submit.prevent="accept">
      <h2 id="asktitle">{{ box.title || 'Please confirm' }}</h2>
      <p id="askmsg">{{ box.message }}</p>
      <label v-if="box.input">{{ box.input.label }}<input ref="field" v-model="text" maxlength="200" autocomplete="off" /></label>
      <div class="askrow" :class="{ stack: box.alt }">
        <button type="button" class="btn ghost" @click="cancel">{{ box.cancel || 'Cancel' }}</button>
        <button v-if="box.alt" type="button" class="btn ghost" @click="box.done('alt')">{{ box.alt }}</button>
        <button ref="okButton" type="submit" class="btn" :class="{ askdanger: box.danger }" :disabled="!!box.input && !text.trim()">{{ box.ok || 'OK' }}</button>
      </div>
    </form>
  </div>
</template>

<script setup lang="ts">
const box = useAskBox()
const text = ref(''), form = ref<HTMLElement | null>(null), field = ref<HTMLInputElement | null>(null), okButton = ref<HTMLButtonElement | null>(null)
let back: HTMLElement | null = null

watch(box, async (now, before) => {
  if (now) {
    if (!before) back = document.activeElement as HTMLElement | null
    text.value = now.value || ''
    await nextTick()
    // a delete or refusal starts on Cancel, so a stray Enter does nothing
    if (now.input) field.value?.focus()
    else if (now.danger) form.value?.querySelector<HTMLButtonElement>('button[type=button]')?.focus()
    else okButton.value?.focus()
  } else back?.focus?.()
})
const cancel = () => box.value?.done(null)
function accept() {
  const b = box.value
  if (!b || (b.input && !text.value.trim())) return
  b.done(b.input ? text.value.trim() : b.alt ? 'ok' : 'yes')
}
/** Tab stays inside the box. */
function keepInside(e: KeyboardEvent) {
  const all = [...(form.value?.querySelectorAll<HTMLElement>('input, button:not(:disabled)') || [])]
  const first = all[0], last = all[all.length - 1]
  if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last?.focus() }
  else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first?.focus() }
}
// leaving the page answers "cancel"
const route = useRoute()
watch(() => route.path, cancel)
</script>

<style scoped>
.askover { position: fixed; inset: 0; z-index: 200; display: grid; place-items: center; padding: 16px; background: rgba(0, 0, 0, .6); overflow: auto; }
.askbox { width: 100%; max-width: 440px; display: grid; gap: 14px; background: var(--s1); color: var(--tx); border: 1px solid var(--line); border-radius: 18px; padding: 22px; box-shadow: 0 20px 60px rgba(0, 0, 0, .35); }
.askbox h2 { margin: 0; font-size: 19px; }
.askbox p { margin: 0; line-height: 1.55; overflow-wrap: anywhere; }
.askbox label { display: grid; gap: 6px; font-size: 13px; color: var(--mu); }
.askbox input { width: 100%; min-height: 44px; font-size: 16px; }
.askrow { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.askrow .btn { height: auto; min-height: 44px; white-space: normal; display: flex; align-items: center; justify-content: center; text-align: center; padding: 8px 12px; }
/* three buttons: one under the other, the main action on top */
.askrow.stack { grid-template-columns: 1fr; }
.askrow.stack .btn[type=submit] { order: -1; }
.askrow.stack .btn:first-child { order: 1; }
.askrow .btn.askdanger { background: var(--bad); border-color: var(--bad); color: #fff; }
</style>
