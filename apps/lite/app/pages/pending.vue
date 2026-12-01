<template>
  <div class="authbox card">
    <AccountHeld />
    <button class="btn ghost" @click="logout">Sign out</button>
  </div>
</template>

<script setup lang="ts">
const { signOut } = useAuth()
async function logout() { await signOut(); await navigateTo('/login') }
</script>
