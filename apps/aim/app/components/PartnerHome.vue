<template>
  <div class="om">
    <h1>{{ d?.kind === 'distributor' ? d?.name || 'Distributor' : 'Hello' + (d?.name ? ', ' + d.name : '') }}</h1>
    <p class="sub">Bring dealers to AIM and Lite. <template v-if="isOpen('earnings')">Earn {{ commRM(d?.fee) }} for each car a dealer you brought buys, delivered and paid within {{ d?.months ?? 2 }} months of their sign-up.</template></p>
    <div v-if="err" class="err" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="msg" class="okmsg" role="status" style="margin-bottom: 12px">{{ msg }}</div>
    <div v-if="loading && !d" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-if="d">
      <div class="omtiles">
        <div class="omtile"><b>{{ d.dealers.length }}</b><span>dealers signed up</span></div>
        <div class="omtile"><b>{{ buying }}</b><span>bought a car</span></div>
        <div class="omtile"><b>{{ counting }}</b><span>still counting</span></div>
        <div v-if="isOpen('earnings')" class="omtile" data-tone="warn"><b>{{ commRM(sum(['earned', 'approved'])) }}</b><span>to be paid</span></div>
      </div>

      <div class="card" aria-label="Your links">
        <h2>Your invite links</h2>
        <p class="muted small" style="margin-bottom: 10px">A dealer who signs up through your link is yours for good. Send the right one: AIM for AP holders, Lite for PAW-J Partner dealers.</p>
        <div v-for="l in linkRows" :key="l.key" class="linkrow">
          <div class="grow"><span class="muted small">{{ l.label }}</span><br /><b class="lnk">{{ l.url }}</b></div>
          <div class="omrow"><a class="btn omb" :href="share(l.url)" target="_blank" rel="noopener">WhatsApp</a><button type="button" class="btn ghost omb" @click="copy(l.url)">Copy</button></div>
        </div>
        <div class="muted small" style="margin-top: 8px">Backup code <b style="font-size: 17px">{{ d.code }}</b> (typed on the sign-up page).
          <template v-if="d.under"> Your commission is paid to <b>{{ d.under }}</b>.</template></div>
      </div>

      <div class="card" aria-label="My dealers">
        <h2>{{ d.kind === 'distributor' ? 'Dealers I brought in myself' : 'My dealers' }}</h2>
        <p v-if="!mine.length" class="muted small">No dealer yet.<template v-if="d.waiting"> {{ d.waiting }} waiting to be confirmed by us.</template> Share your link to start.</p>
        <div class="tw" v-else>
          <table class="dt">
            <thead><tr><th>Dealer</th><th>Status</th><th>Counts until</th><th class="r">Cars</th></tr></thead>
            <tbody><tr v-for="(r, i) in mine" :key="i"><td><b>{{ r.name }}</b></td><td><span class="chip" :class="r.over ? '' : 'ac'">{{ r.over ? 'Period ended' : r.stage }}</span></td><td>{{ omDay(r.until) }}</td><td class="r">{{ r.cars }}</td></tr></tbody>
          </table>
        </div>
        <p class="muted small" style="margin-top: 10px">You see only the dealer's name, status and car count. Prices, bids and costs stay private. Buyers pay the company only.</p>
      </div>
      <PartnerCompany />
      <NuxtLink v-if="d.kind === 'distributor'" to="/network" class="muted small">See the whole network, including your team's dealers</NuxtLink>
    </template>
  </div>
</template>

<script setup lang="ts">
const { d, err, loading, load, sum, links } = usePartner()
const { isOpen } = useAimAccess()
const msg = ref('')
const mine = computed(() => (d.value?.dealers || []).filter((r: any) => r.mine))
const buying = computed(() => (d.value?.dealers || []).filter((r: any) => r.cars > 0).length)
const counting = computed(() => (d.value?.dealers || []).filter((r: any) => !r.over).length)
const linkRows = computed(() => {
  const l = links.value; if (!l) return []
  const rows = [{ key: 'aim', label: 'AIM dealer sign-up', url: l.aim }]
  if (l.lite !== l.aim) rows.push({ key: 'lite', label: 'Lite (PAW-J Partner) dealer sign-up', url: l.lite })
  rows.push({ key: 'walk', label: 'A buyer with no account (we call them)', url: l.walkin })
  return rows
})
const share = (u: string) => 'https://wa.me/?text=' + encodeURIComponent(`Join us and buy cars from Japan auctions: ${u}`)
async function copy(u: string) { try { await navigator.clipboard.writeText(u); msg.value = 'Link copied' } catch { msg.value = 'Your link: ' + u } }
onMounted(() => load(true))
</script>

<style scoped>
.linkrow { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; padding: 8px 0; border-top: 1px solid var(--line); }
.linkrow:first-of-type { border-top: 0; }
.lnk { overflow-wrap: anywhere; font-size: 14px; }
.grow { flex: 1 1 260px; min-width: 0; }
.tw { overflow-x: auto; }
.dt { width: 100%; border-collapse: collapse; }
.dt th, .dt td { text-align: left; padding: 8px 6px; border-bottom: 1px solid var(--line); font-size: 14px; }
.dt th { color: var(--mu); font-weight: 500; } .dt .r { text-align: right; }
</style>
