<template>
  <div class="card" :aria-label="t('Payments', '入出金')">
    <h2>{{ t('Payments', '入出金') }}</h2>
    <div v-if="err" class="err">{{ err }}</div>
    <template v-else-if="rows">
      <div class="kv"><span>{{ t('Received from the dealer', 'ディーラー入金済み') }}</span><b>{{ yen(got) }}</b></div>
      <div class="kv"><span>{{ t('Paid by us', '当社支払済み') }}</span><b>{{ yen(gave) }}</b></div>
      <div class="kv total"><span>{{ got - gave >= 0 ? t('We are ahead by', '手元超過') : t('We are financing', '当社立替中') }}</span><b>{{ yen(Math.abs(got - gave)) }}</b></div>

      <h3>{{ t('Dealer pays us', 'ディーラーからの入金') }}</h3>
      <p v-if="!money?.issued" class="muted small">{{ money?.invoice ? t('The invoice is not issued yet.', '請求書は未発行です。') : t('No invoice yet. Dealer payments come from the invoice.', '請求書がまだありません。入金は請求書から表示します。') }}</p>
      <template v-else>
        <div class="kv"><span>{{ t('Invoice', '請求') }} {{ money.invoice_no || money.no }}</span><b>{{ yen(money.total) }}</b></div>
        <div class="kv"><span>{{ t('Deposit', '手付金') }} · {{ t('due ', '期限 ') }}{{ money.deposit_due || '—' }}</span><b><span class="chip" :class="money.soft_ok ? 'ok' : 'warn'">{{ money.soft_ok ? t('Received', '入金済み') : yen(money.deposit_left) + ' ' + t('to come', '未入金') }}</span></b></div>
        <div class="kv"><span>{{ t('Balance', '残金') }} · {{ money.balance_due ? t('due ', '期限 ') + money.balance_due : t('due date set when the ETA is known', 'ETA確定後に期限設定') }}</span><b><span class="chip" :class="money.paid_ok ? 'ok' : 'warn'">{{ money.paid_ok ? t('Paid in full', '全額入金済み') : yen(money.outstanding) + ' ' + t('outstanding', '未入金') }}</span></b></div>
        <p v-if="Number(money.waiting) > 0" class="small muted">{{ t('Waiting to be confirmed', '確認待ち') }}: {{ yen(money.waiting) }}</p>
        <NuxtLink v-if="isStaff" :to="`/money/${money.id}`" class="ac small">{{ t('Open the invoice', '請求を開く') }}</NuxtLink>
      </template>

      <h3>{{ t('We pay', '当社の支払') }}</h3>
      <p class="muted small">{{ t('The winning price and the cost lines saved above, each with a due date and the day paid.', '落札価格と上で保存した費用に、期限と支払日を記録します。') }}</p>
      <JpPayLine v-for="r in rows" :key="r.kind + r.id" :row="r" :today="today" @changed="emit('changed')" />
      <p v-if="!rows.length" class="muted small">{{ t('Nothing to pay yet.', '支払はまだありません。') }}</p>
    </template>
    <div v-else class="muted small">{{ t('Loading ...', '読み込み中 ...') }}</div>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ file: any; stamp: number }>()
const emit = defineEmits<{ changed: [] }>()
const db = useDb()
const { t, yen } = useJp()
const { isStaff } = useAuth()
const rows = ref<any[] | null>(null), money = ref<any>(null), err = ref('')
const today = new Date(Date.now() + 9 * 3_600_000).toISOString().slice(0, 10)      // paid dates are Japan dates
const got = computed(() => (money.value?.issued ? Number(money.value.net) : 0))
const gave = computed(() => (rows.value || []).filter((r) => r.paid_on).reduce((s, r) => s + r.amount, 0))
async function load() {
  const f = props.file
  const [c, m] = await Promise.all([db.from('order_costs').select('*').eq('file_id', f.id).order('updated_at'), db.rpc('jp_file_money', { p_file: f.id })])
  if (c.error || m.error) { err.value = /jp_file_money/.test(m.error?.message || '') ? t('Run database file 96 first.', 'データベース更新96を先に実行してください。') : (c.error || m.error)!.message; return }
  err.value = ''; money.value = m.data
  const list: any[] = []
  const base = { file_id: f.id, dir: 'out' }
  if (f.result === 'won' && Number(f.won_price_jpy) > 0) list.push({ ...base, kind: 'car', id: f.id, what: 'car', party: f.auction_house, amount: Number(f.won_price_jpy), due: f.auction_due, paid_on: f.auction_paid_on })
  for (const x of (c.data || []) as any[]) if (Number(x.amount_jpy) > 0) list.push({ ...base, kind: 'cost', id: x.id, what: x.label, item_key: x.item_key, party: x.party, amount: Number(x.amount_jpy), due: x.due_on, paid_on: x.paid_on, estimate: x.status === 'estimate' })
  rows.value = list
}
watch(() => props.stamp, load)
watch(() => [props.file.won_price_jpy, props.file.result], load)
onMounted(load)
</script>

<style scoped>
h3 { font-size: 13.5px; margin: 16px 0 4px; }
</style>
