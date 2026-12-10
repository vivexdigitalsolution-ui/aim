<template>
  <div>
    <h1>Ready stock</h1>
    <p class="sub">Cars we already own in Japan, ready to ship. The price is CIF Malaysia. Open a car for the photos, the auction sheet and the import price.<template v-if="isStaff"> You see every priced stock car; dealers only see the ones switched on in Japan &rsaquo; Stock.</template></p>

    <div class="row wrap" style="gap: 8px; margin-bottom: 14px">
      <input v-model="q" class="search" placeholder="Search make, model" aria-label="Search" />
      <select v-model="brand" aria-label="Make"><option value="">All makes</option><option v-for="b in brands" :key="b" :value="b">{{ b }}</option></select>
      <select v-model="sort" aria-label="Sort"><option value="new">Newest</option><option value="low">Price: low to high</option><option value="high">Price: high to low</option><option value="km">Mileage: lowest</option></select>
      <span class="grow" />
      <span class="muted small">{{ list.length }} car{{ list.length === 1 ? '' : 's' }}</span>
    </div>
    <div v-if="err" class="err" style="margin-bottom: 10px">{{ err }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <div v-else-if="!list.length && !err" class="card muted">No ready stock to show right now. Check again soon.</div>

    <div class="rsgrid">
      <NuxtLink v-for="c in list" :key="c.id" :to="'/ready-stock/' + c.id" class="rscard">
        <div class="ph"><img v-if="c.photos?.[0]" :src="c.photos[0]" loading="lazy" alt="" /><span v-else class="muted small">no photo</span></div>
        <div class="bd">
          <b>{{ c.brand }} {{ c.model }}</b>
          <div v-if="c.reserved || c.public === false" class="row wrap" style="gap: 4px; justify-content: flex-start"><span v-if="c.reserved" class="chip warn">Reserved</span><span v-if="c.public === false" class="chip">Not shown to dealers</span></div>
          <div class="muted small">{{ [c.mfg_year, c.grade ? 'grade ' + c.grade : null, c.mileage_km != null ? Number(c.mileage_km).toLocaleString('en-US') + ' km' : null].filter(Boolean).join(' · ') }}</div>
          <div class="pr">{{ rm(c.price_jpy) }} <small class="muted">CIF · ¥{{ Number(c.price_jpy).toLocaleString('en-US') }}</small></div>
        </div>
      </NuxtLink>
    </div>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isStaff } = useAuth()
const { loadRate, rm } = useRate()
const rows = ref<any[]>([]), loading = ref(true), err = ref(''), q = ref(''), brand = ref(''), sort = ref('new')
const brands = computed(() => [...new Set(rows.value.map((c) => c.brand).filter(Boolean))].sort())
const list = computed(() => {
  const s = q.value.trim().toLowerCase()
  const out = rows.value.filter((c) => (!brand.value || c.brand === brand.value) && (!s || `${c.brand} ${c.model} ${c.grade || ''}`.toLowerCase().includes(s)))
  const by: Record<string, (a: any, b: any) => number> = { low: (a, b) => a.price_jpy - b.price_jpy, high: (a, b) => b.price_jpy - a.price_jpy, km: (a, b) => (a.mileage_km ?? 1e9) - (b.mileage_km ?? 1e9) }
  return by[sort.value] ? [...out].sort(by[sort.value]) : out
})
onMounted(async () => {
  try {
    await loadRate().catch(() => {})
    const { data, error } = await db.rpc('ready_stock_list')
    if (error) throw error
    rows.value = (data as any[]) || []
  } catch (e: any) { err.value = /ready_stock_list|schema cache/.test(String(e.message)) ? 'Ready stock is not set up yet.' : e.message } finally { loading.value = false }
})
</script>

<style scoped>
.search { height: 38px; min-width: 200px; flex: 1 1 200px; max-width: 320px; }
.rsgrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 14px; }
.rscard { display: block; background: var(--s); border: 1px solid var(--line); border-radius: 14px; overflow: hidden; color: inherit; text-decoration: none; }
.rscard:hover { border-color: var(--ac); }
.ph { aspect-ratio: 4 / 3; background: var(--s2); display: grid; place-items: center; } .ph img { width: 100%; height: 100%; object-fit: cover; display: block; }
.bd { padding: 12px; display: grid; gap: 4px; }
.pr { font-size: 18px; font-weight: 800; margin-top: 4px; }
@media (max-width: 520px) { .rsgrid { grid-template-columns: 1fr 1fr; gap: 10px; } .bd { padding: 9px; } .pr { font-size: 15px; } }
</style>
