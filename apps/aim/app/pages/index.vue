<template>
  <DashStaff v-if="isStaff" />
  <DashCustomer v-else-if="profile?.role === 'customer'" />
  <DashPartner v-else-if="isPartner" />
  <div v-else><MoneyWarning /><DashAp /></div>
</template>

<script setup lang="ts">
// The home page: one dashboard per kind of user (staff, AP holder, walk-in customer).
const { isStaff, profile } = useAuth()
const { isPartner } = useLook()
</script>
