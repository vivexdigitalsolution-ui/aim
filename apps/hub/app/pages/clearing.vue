<template><div /></template>

<script setup lang="ts">
// Clearing is now Bank reconciliation. Old links and bookmarks arrive here.
definePageMeta({ middleware: () => navigateTo('/reconciliation', { replace: true }) })
</script>
