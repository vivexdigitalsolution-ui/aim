<template>
  <div v-if="late.length || order" class="mw">
    <div v-if="late.length" class="mwbox" role="alert">
      <b>You have a late payment</b>
      <div v-for="l in late" :key="l.no + l.what">{{ omWhat[l.what] || 'Payment' }} {{ omFmt(l.currency, l.amount) }} for {{ l.no }} ({{ l.car }}) is {{ l.days }} {{ l.days === 1 ? 'day' : 'days' }} late. Please pay it. Late payments lower your payment rating.</div>
      <NuxtLink v-if="$route.path !== '/payments'" to="/payments" class="ac">Go to my payments</NuxtLink>
    </div>
    <template v-if="order">
      <label class="mwcheck"><input v-model="agreed" type="checkbox" /><span>I agree: once the car is bought I cannot cancel. Refusing it can mean paying the loss, suspension or termination.</span></label>
      <label v-if="late.length" class="mwcheck"><input v-model="seen" type="checkbox" /><span>I have seen the late payment warning.</span></label>
    </template>
  </div>
</template>

<script setup lang="ts">
// order = shown above a "send my order" button: the dealer ticks before the button works. Otherwise only the late banner.
const props = defineProps<{ order?: boolean }>()
const ok = defineModel<boolean>('ok')
const db = useDb()
const { profile } = useAuth()
const late = ref<any[]>([]), agreed = ref(false), seen = ref(false)
watchEffect(() => { ok.value = !props.order || (agreed.value && (!late.value.length || seen.value)) })
onMounted(async () => {
  if (profile.value?.role !== 'ap_holder') return
  const { data, error } = await db.rpc('my_late')
  if (!error && Array.isArray(data)) late.value = data
})
</script>

<style scoped>
.mw { display: grid; gap: 10px; margin: 10px 0; }
.mwbox { background: var(--warnbg); border: 1px solid var(--warn); border-radius: 12px; padding: 12px 14px; display: grid; gap: 6px; line-height: 1.5; }
.mwbox b { color: var(--warn); }
.mwcheck { display: flex; gap: 10px; align-items: flex-start; font-size: 13px; line-height: 1.45; min-height: 32px; }
.mwcheck input { width: 20px; height: 20px; flex: none; }
</style>
