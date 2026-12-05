<template>
  <div class="jplang" role="group" aria-label="Language">
    <button type="button" :class="{ on: lang === 'en' }" :aria-pressed="lang === 'en'" @click="setLang('en')">English</button>
    <button type="button" :class="{ on: lang === 'ja' }" :aria-pressed="lang === 'ja'" @click="setLang('ja')">日本語</button>
  </div>
</template>

<script setup lang="ts">
const { lang, setLang } = useJp()
</script>

<style scoped>
.jplang { display: inline-flex; border: 1px solid var(--line); border-radius: 10px; overflow: hidden; flex: none; }
.jplang button { background: var(--s2); border: 0; padding: 7px 12px; cursor: pointer; color: inherit; font: inherit; }
.jplang button.on { background: var(--ac); color: var(--onac, #1a0b05); font-weight: 700; }
</style>
