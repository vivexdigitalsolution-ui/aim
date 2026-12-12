<template>
  <div class="bdk">
    <h1>Bidding desk</h1>
    <p class="sub">Every car waiting for the auction. Press the button when the bid is placed or the one price offer is submitted. The platform's answer (won or lost) is entered in the car's step 2.</p>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 10px">{{ err }}</div>
    <div class="bdseg" role="tablist" aria-label="Bidding desk">
      <button v-for="x in TABS" :key="x.key" type="button" role="tab" :aria-selected="tab === x.key" :class="{ on: tab === x.key }" @click="tab = x.key">{{ x.label }} · {{ counts[x.key] }}</button>
    </div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>
    <template v-else>
      <div v-if="!rows.length" class="card muted">{{ tab === 'todo' ? 'Nothing to place. Every car waiting for the auction has its bid in.' : tab === 'wait' ? 'No bid is waiting for an answer.' : 'No results yet.' }}</div>
      <div v-for="r in rows" :key="r.id" class="card bdcard">
        <div class="bdtop"><b>{{ r.no }} · {{ [r.brand, r.model, r.grade, r.mfg_year].filter(Boolean).join(' ') }}</b><span class="muted">{{ partyOf(r) }}</span>
          <span v-if="tab !== 'done' && when(r)" class="chip" :class="when(r).cls">{{ when(r).text }}</span>
          <span v-if="tab === 'done'" class="chip" :class="r.result === 'won' ? 'ok' : ''">{{ r.result === 'won' ? 'Won ' + yen(r.won_price_jpy) : 'Lost ' + (r.lost_price_jpy != null ? 'at ' + yen(r.lost_price_jpy) : '') }}</span></div>
        <div class="bdfacts">
          <div><span>Auction</span>{{ [r.auction_house, r.lot_no ? 'lot ' + r.lot_no : ''].filter(Boolean).join(' · ') || '—' }}</div>
          <div><span>Auction date</span>{{ r.auction_date || '—' }}</div>
          <div><span>Dealer's highest offer</span>{{ r.offer_jpy ? yen(r.offer_jpy) : '—' }}</div>
          <div><span>Bought by</span>{{ r.purchase_type === 'buy' ? 'One price' : r.purchase_type === 'bid' ? 'Bidding' : '—' }}</div>
        </div>
        <div class="bdact">
          <template v-if="tab === 'todo'"><button class="btn" :disabled="busy === r.id" @click="mark(r, true)">{{ r.purchase_type === 'buy' ? 'Submitted (one price)' : 'Bid placed' }}</button></template>
          <template v-else-if="tab === 'wait'">
            <span class="muted small">{{ r.purchase_type === 'buy' ? 'Submitted' : 'Bid placed' }} {{ r.tick.done_at ? ago(r.tick.done_at) : '' }}{{ r.tick.who ? ' by ' + r.tick.who : '' }}. Waiting for the answer.</span>
            <NuxtLink :to="'/japan/' + r.id" class="btn">Enter result: won / lost</NuxtLink>
            <button class="btn ghost" :disabled="busy === r.id" @click="mark(r, false)">Undo</button>
          </template>
          <NuxtLink :to="'/japan/' + r.id" class="btn ghost">Open car</NuxtLink>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { user } = useAuth()
const { yen, partyOf } = useJp()
const TABS = [{ key: 'todo', label: 'To place' }, { key: 'wait', label: 'Waiting for result' }, { key: 'done', label: 'Done' }] as const
const tab = ref<'todo' | 'wait' | 'done'>('todo')
const loading = ref(true), err = ref(''), busy = ref('')
const files = ref<any[]>([])
const BID = 'bidding.bid'
const COLS = 'id,no,round,result,brand,model,grade,mfg_year,party_name,dealer_id,auction_house,lot_no,auction_date,offer_jpy,purchase_type,won_price_jpy,lost_price_jpy,closed_at,created_at'
async function load() {
  loading.value = true; err.value = ''
  const [o, d] = await Promise.all([
    db.from('car_files').select(COLS).eq('result', 'bidding').is('closed_at', null).order('auction_date', { ascending: true, nullsFirst: false }).limit(300),
    db.from('car_files').select(COLS).in('result', ['won', 'lost']).order('updated_at', { ascending: false }).limit(30)])
  if (o.error || d.error) { err.value = (o.error || d.error)!.message; loading.value = false; return }
  const list = [...((o.data as any[]) || []), ...((d.data as any[]) || [])]
  const ids = list.map((x) => x.id)
  const t = ids.length ? await db.from('car_task_ticks').select('file_id,round,done_at,done_by').eq('task', BID).in('file_id', ids) : { data: [], error: null as any }
  if (t.error) err.value = t.error.message
  const p = await db.rpc('japan_people'); const names: Record<string, string> = {}
  for (const s of ((p.data as any)?.staff || [])) names[s.id] = s.name
  const tk = new Map<string, any>()
  for (const x of (t.data as any[]) || []) tk.set(x.file_id + ':' + x.round, { done_at: x.done_at, who: names[x.done_by] || '' })
  files.value = list.map((x) => ({ ...x, tick: tk.get(x.id + ':' + x.round) || null }))
  loading.value = false
}
const open = computed(() => files.value.filter((x) => x.result === 'bidding'))
const lists = computed(() => ({ todo: open.value.filter((x) => !x.tick), wait: open.value.filter((x) => x.tick), done: files.value.filter((x) => x.result !== 'bidding') }))
const counts = computed(() => ({ todo: lists.value.todo.length, wait: lists.value.wait.length, done: lists.value.done.length }))
const rows = computed(() => lists.value[tab.value])
const myt = () => new Date(Date.now() + 8 * 3600_000).toISOString().slice(0, 10)
function when(r: any) {
  if (!r.auction_date) return null
  const n = Math.round((Date.parse(r.auction_date) - Date.parse(myt())) / 86_400_000)
  return n < 0 ? { text: `auction was ${-n} day(s) ago`, cls: 'bad' } : n === 0 ? { text: 'auction today', cls: 'warn' } : n === 1 ? { text: 'auction tomorrow', cls: 'warn' } : { text: `auction in ${n} days`, cls: '' }
}
const ago = (iso: string) => new Date(iso).toLocaleString('en-GB', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Kuala_Lumpur' })
async function mark(r: any, on: boolean) {
  busy.value = r.id; err.value = ''
  const x = on ? await db.from('car_task_ticks').upsert({ file_id: r.id, round: r.round, task: BID, done_by: user.value?.id }, { onConflict: 'file_id,round,task' }) : await db.from('car_task_ticks').delete().eq('file_id', r.id).eq('round', r.round).eq('task', BID)
  busy.value = ''
  if (x.error) { err.value = x.error.message; return }
  await load()
}
onMounted(load)
</script>

<style scoped>
.bdseg { display: inline-flex; flex-wrap: wrap; border: 1px solid var(--line, #333); border-radius: 10px; overflow: hidden; margin: 8px 0 14px }
.bdseg button { border: 0; border-right: 1px solid var(--line, #333); background: transparent; color: inherit; font: inherit; font-weight: 600; height: var(--ctl-h, 40px); padding: 0 18px; cursor: pointer }
.bdseg button:last-child { border-right: 0 } .bdseg button.on { background: var(--ac, #ff6a33); color: #fff }
.bdcard { margin-bottom: 12px }
.bdtop { display: flex; flex-wrap: wrap; gap: 6px 14px; align-items: baseline }
.bdfacts { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 8px 16px; margin: 10px 0 }
.bdfacts span { display: block; color: var(--mu, #9a9a9a); font-size: 12px }
.bdact .btn { display: inline-flex; align-items: center; justify-content: center; box-sizing: border-box; height: 40px; line-height: 1; text-decoration: none }
.bdact { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; border-top: 1px solid var(--line, #333); padding-top: 12px }
@media (max-width: 640px) { .bdact .btn { flex: 1 } }
</style>
