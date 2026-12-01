<template>
  <LegalPage title="Terms and Conditions" intro="These terms cover your AIM account, your plan and bid orders. AIM is run by [registered company name and number]." :sections="TERMS" :other="{ to: '/privacy', label: 'Privacy Policy' }" />
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
useHead({ title: 'Terms and Conditions · AIM' })
</script>
