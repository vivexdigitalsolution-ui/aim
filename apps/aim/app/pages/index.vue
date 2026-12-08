<template>
  <PartnerHome v-if="isPartnerRole" />
  <DashCustomer v-else-if="profile?.role === 'customer'" />
  <DashPartner v-else-if="isPartner" />
  <div v-else><MoneyWarning /><DashAp /></div>
</template>

<script setup lang="ts">
// The home page: one dashboard per kind of user (AIM dealer, Partner dealer, walk-in viewer). The staff home is in the hub.
const { profile, isPartnerRole } = useAuth()
const { isPartner } = useLook()
</script>
