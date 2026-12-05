<template>
  <div class="card" aria-label="Your bid order">
    <h2>Your bid order</h2>
    <div v-if="open" class="okmsg" style="margin: 10px 0">
      You have an order of <b>{{ rm(open.max_bid_jpy) }}</b> ({{ yen(open.max_bid_jpy) }}) —
      {{ open.status === 'placed' ? 'placed by our team, it can no longer be changed.' : 'waiting for our team. You can change or cancel it until it is placed.' }}
    </div>
    <div class="cur" role="group" aria-label="Currency"><button type="button" :class="{ on: cur === 'RM' }" @click="setCur('RM')">RM</button><button type="button" :class="{ on: cur === 'JPY' }" @click="setCur('JPY')">¥</button></div>
    <template v-if="!open || open.status === 'pending'">
      <button v-if="suggest" type="button" class="btn ghost sm" style="margin-top: 8px" @click="bidInput = fromJpy(suggest)">Use the recommended bid</button>
      <label class="fld">Your highest bid ({{ unit }})
        <NumInput v-model="bidInput" :placeholder="'e.g. ' + examples" />
      </label>
      <div class="muted small" style="margin: 6px 0 10px">
        <template v-if="bidJpy > 0">We bid in yen steps of ¥5,000: your order will be <b>{{ yen(bidJpy) }}</b> (about {{ rm(bidJpy) }}). {{ bidMeaning(sees) }}</template>
        <template v-else>Type the most you want to pay, in {{ unit }}.</template>
      </div>
      <textarea v-model="note" rows="2" placeholder="Note for our team (optional)" style="width: 100%"></textarea>
      <MoneyWarning v-model:ok="mwOk" order />
      <div v-if="msg" :class="msgOk ? 'okmsg' : 'err'" style="margin-top: 10px">{{ msg }}</div>
      <div class="row wrap" style="gap: 8px; margin-top: 12px">
        <button class="btn" :disabled="busy || bidJpy <= 0 || closed || !mwOk" @click="submit">{{ open ? 'Update order' : 'Place bid order' }}</button>
        <button v-if="open" class="btn ghost down" :disabled="busy" @click="cancel">Cancel order</button>
      </div>
    </template>
    <div v-if="closed" class="err" style="margin-top: 10px">The bid deadline for this car has passed.</div>
  </div>
</template>

<script setup lang="ts">
import { BID_STEP } from '@aim/core'
// A dealer's bid order on one auction car: typed in RM or yen, always saved in yen steps of 5,000. The database checks the limits.
const props = defineProps<{ car: any; suggest?: number | null }>()
const db = useDb()
const { myBids, openOn, seesWonPrice } = useMyBids()
const sees = ref(false)
const now = useNow()
const { rate, loadRate, rm, yen, rmToBidJpy, cur, loadCur, setCur } = useLite()
const open = ref<any>(null), bidInput = ref<number | null>(null), note = ref(''), busy = ref(false), msg = ref(''), msgOk = ref(false), mwOk = ref(false)
const closed = computed(() => !props.car || new Date(props.car.bid_deadline).getTime() <= now.value)
const unit = computed(() => (cur.value === 'JPY' ? '¥' : 'RM'))
const bidJpy = computed(() => (cur.value === 'JPY' ? Math.floor((Number(bidInput.value) || 0) / BID_STEP) * BID_STEP : rmToBidJpy(Number(bidInput.value) || 0)))
const fromJpy = (jpy: number) => (cur.value === 'JPY' ? Math.round(jpy) : Math.round((jpy * rate.value) / 1000) * 1000)
const examples = computed(() => fromJpy(props.car?.start_price_jpy || 0).toLocaleString('en-US'))
// switching RM / yen converts what is already typed, so the same bid stays the same
watch(cur, (n, was) => {
  const v = bidInput.value
  if (!v) return
  const jpy = was === 'JPY' ? v : rate.value > 0 ? v / rate.value : 0
  bidInput.value = n === 'JPY' ? Math.round(jpy / BID_STEP) * BID_STEP : Math.round((jpy * rate.value) / 1000) * 1000
})
async function loadOpen() {
  const [rows, mine] = await Promise.all([myBids().catch(() => []), seesWonPrice()])
  open.value = openOn(rows, props.car.id)
  sees.value = open.value ? open.value.sees_won_price === true : mine
}
async function submit() {
  msg.value = ''; busy.value = true
  try {
    const { error } = await db.rpc('place_bid', { p_lot: props.car.id, p_max: bidJpy.value, p_note: note.value.trim() || null })
    if (error) throw error
    await loadOpen(); msgOk.value = true; msg.value = 'Your bid order is saved. Our team will place it at the auction.'
  } catch (e: any) { msgOk.value = false; msg.value = e.message } finally { busy.value = false }
}
async function cancel() {
  if (!open.value || !(await askYes('Cancel this bid order?', { title: 'Cancel bid order', ok: 'Cancel the order', cancel: 'Keep it', danger: true }))) return
  busy.value = true; msg.value = ''
  try { const { error } = await db.rpc('cancel_bid', { p_bid: open.value.id }); if (error) throw error; open.value = null; bidInput.value = null; msgOk.value = true; msg.value = 'Order cancelled.' }
  catch (e: any) { msgOk.value = false; msg.value = e.message } finally { busy.value = false }
}
onMounted(async () => {
  loadCur()
  await loadRate().catch(() => {})
  await loadOpen()
  if (open.value) bidInput.value = fromJpy(open.value.max_bid_jpy)
})
</script>

<style scoped>
.cur { display: inline-flex; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; margin-top: 8px; }
.cur button { background: transparent; border: 0; color: inherit; padding: 6px 14px; cursor: pointer; font-weight: 600; } .cur button.on { background: var(--ac); color: #fff; }
.fld { display: grid; gap: 5px; color: var(--mu); font-size: 13px; margin-top: 10px; } .fld input { width: 100%; }
textarea { background: var(--s2); border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; color: inherit; font: inherit; }
</style>
