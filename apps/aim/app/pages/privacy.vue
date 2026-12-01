<template>
  <LegalPage title="Privacy Policy" intro="This explains what personal data AIM uses, why, who receives it and what you can ask us to do. [Registered company name and number, address] is responsible for your data." :sections="PRIVACY" :other="{ to: '/terms', label: 'Terms and Conditions' }" />
</template>

<script setup lang="ts">
definePageMeta({ layout: false })
useHead({ title: 'Privacy Policy · AIM' })
</script>
