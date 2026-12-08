<template><div /></template>

<script setup lang="ts">
// The Japan company page moved: it is now Company profile (Office). Old links and bookmarks arrive here.
definePageMeta({ middleware: () => navigateTo('/company', { replace: true }) })
</script>
