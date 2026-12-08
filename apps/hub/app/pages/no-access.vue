<template>
  <div style="max-width: 560px">
    <h1>Not allowed</h1>
    <p class="sub">You do not have access to this screen. If you need it, ask an admin to switch it on for your role.</p>
    <NuxtLink v-if="home" :to="home" class="btn pri">Go to {{ label }}</NuxtLink>
  </div>
</template>

<script setup lang="ts">
const { first } = useAccess()
const home = computed(() => first())
const label = computed(() => SCREENS.find((s) => s.to === home.value)?.label || 'my screens')
</script>
