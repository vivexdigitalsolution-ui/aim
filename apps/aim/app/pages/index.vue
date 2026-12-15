<template>
  <DashCustomer v-if="profile?.role === 'customer'" />
  <div v-else-if="isPartner" class="phome"><DashPartner /></div>
  <div v-else><MoneyWarning /><DashAp /></div>
</template>

<script setup lang="ts">
// The home page: one dashboard per kind of user (AIM dealer, Partner dealer, walk-in viewer). The staff home is in the hub.
// Distributor and marketing people see the AIM dealer's dashboard; their own screens are under "My".
const { profile } = useAuth()
const { isPartner } = useLook()
</script>

<style scoped>
.phome { max-width: 1320px; margin: 0 auto; }
</style>
