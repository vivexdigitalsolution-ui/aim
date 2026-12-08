<template>
  <div v-if="c" class="card co" aria-label="The company">
    <div class="cohead">
      <img v-if="c.logo" :src="c.logo" :alt="c.name" class="logo" />
      <div class="grow"><h2>{{ c.name }}</h2><div v-if="c.name_ja" class="muted small" lang="ja">{{ c.name_ja }}</div></div>
    </div>
    <p v-if="c.about" class="about">{{ c.about }}</p>
    <dl class="facts">
      <div v-if="c.address"><dt>Address</dt><dd>{{ c.address }}</dd></div>
      <div v-if="c.address_ja"><dt>住所</dt><dd lang="ja">{{ c.address_ja }}</dd></div>
      <div v-if="c.representative"><dt>Representative</dt><dd>{{ c.representative }}</dd></div>
      <div v-if="c.established"><dt>Established</dt><dd>{{ c.established }}</dd></div>
      <div v-if="c.licence_no"><dt>Used-car dealer licence</dt><dd>{{ c.licence_no }}</dd></div>
      <div v-if="c.reg_no"><dt>Corporate number</dt><dd>{{ c.reg_no }}</dd></div>
      <div v-if="c.hours"><dt>Opening hours</dt><dd>{{ c.hours }}</dd></div>
      <div v-if="c.tel"><dt>Telephone</dt><dd><a :href="'tel:' + c.tel.replace(/[^+\d]/g, '')">{{ c.tel }}</a></dd></div>
      <div v-if="c.whatsapp"><dt>WhatsApp</dt><dd><a :href="'https://wa.me/' + c.whatsapp.replace(/\D/g, '')" target="_blank" rel="noopener">{{ c.whatsapp }}</a></dd></div>
      <div v-if="c.email"><dt>Email</dt><dd><a :href="'mailto:' + c.email">{{ c.email }}</a></dd></div>
      <div v-if="c.website"><dt>Website</dt><dd><a :href="c.website" target="_blank" rel="noopener">{{ c.website.replace(/^https?:\/\//, '') }}</a></dd></div>
    </dl>
    <p v-if="!hasFacts" class="muted small" style="margin: 0">The company details are not filled in yet.</p>
  </div>
</template>

<script setup lang="ts">
// Who we are, for a marketing person or distributor to present. Read from the company profile in the hub (database update 105); no bank or invoice details.
const db = useDb()
const c = ref<any>(null)
const hasFacts = computed(() => !!c.value && ['address', 'tel', 'email', 'website', 'licence_no', 'about', 'representative'].some((k) => c.value[k]))
onMounted(async () => { const r = await db.rpc('company_public', { p_logo: true }); if (!r.error) c.value = r.data })
</script>

<style scoped>
.co { display: grid; gap: 12px; }
.cohead { display: flex; gap: 14px; align-items: center; flex-wrap: wrap; } .cohead h2 { margin: 0; }
.logo { max-height: 56px; max-width: 160px; object-fit: contain; border-radius: 8px; background: #fff; padding: 4px; }
.grow { flex: 1 1 200px; min-width: 0; }
.about { margin: 0; line-height: 1.6; white-space: pre-line; }
.facts { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 10px 18px; margin: 0; }
.facts dt { color: var(--mu); font-size: 12px; } .facts dd { margin: 2px 0 0; font-size: 14px; overflow-wrap: anywhere; }
</style>
