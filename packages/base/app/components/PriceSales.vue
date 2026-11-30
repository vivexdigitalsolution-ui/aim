<template>
  <div>
    <button class="btn ghost sm open" type="button" @click="show">Check the sales used (staff)</button>
    <Teleport to="body">
      <div v-if="isOpen" class="psbg" @click.self="isOpen = false" @keydown.esc="isOpen = false">
        <div class="card psbox" role="dialog" aria-modal="true" aria-label="Sales used for the recommended price">
          <div class="pshead">
            <div>
              <h2>Sales used for the recommended price</h2>
              <div class="muted small">{{ car.brand }} {{ car.model }} · {{ car.model_code || 'no chassis code' }} · {{ car.mfg_year }} · score {{ car.grade }} · {{ km(car.mileage_km) }} · {{ car.color || 'no colour' }}</div>
            </div>
            <button ref="closer" class="btn ghost sm" type="button" @click="isOpen = false">Close</button>
          </div>

          <div v-if="loading" class="muted">Reading the sales ...</div>
          <div v-else-if="err" class="err">{{ err }}</div>
          <template v-else>
            <!-- the list is worked out again here: it must give the same figures as the page shows -->
            <div v-if="!matches" class="err">These sales give {{ result ? yen(result.price) + ' from ' + result.n + ' sale(s)' : 'no price' }}, but the page shows {{ yen(rec.price_jpy) }} from {{ rec.sales }}. The sales may have changed since the page was opened (reload it). If it stays, please report this car.</div>
            <template v-if="result">
              <div class="small">{{ result.basis }}</div>
              <div class="sums">
                <div class="lo"><span>Lowest</span><b>{{ yen(result.low) }}</b></div>
                <div><span>Recommended</span><b>{{ yen(result.price) }}</b></div>
                <div class="hi"><span>Highest</span><b>{{ yen(result.high) }}</b></div>
              </div>
              <div class="muted small">{{ yen(total) }} ÷ {{ result.n }} = {{ yen(total / result.n) }}, rounded up to the next ¥5,000 = {{ yen(result.price) }}<template v-if="matches"> · same as on the page ✓</template></div>
              <div class="scroll">
                <table>
                  <thead><tr><th>Sold on</th><th>Sold price</th><th>Venue</th><th>Lot</th><th>Model and trim</th><th>Code</th><th>Year</th><th class="r">Mileage</th><th>Colour</th><th>Score</th><th>Gear</th></tr></thead>
                  <tbody>
                    <tr v-for="s in rows" :key="s.id" :class="{ lo: s.price === result.low, hi: s.price === result.high }">
                      <td>{{ day(s.auction_date) }}</td><td><b>{{ yen(s.price) }}</b><span v-if="s.price === result.low" class="tag tlo">Lowest</span><span v-if="s.price === result.high" class="tag thi">Highest</span></td><td>{{ s.venue }}</td><td>{{ s.lot_no }}</td><td>{{ s.model }}</td><td>{{ s.model_code || '—' }}</td><td>{{ s.mfg_year }}</td>
                      <td class="r">{{ km(s.mileage_km) }}</td><td>{{ s.color || '—' }}</td><td>{{ s.grade }}</td><td>{{ s.transmission || '—' }}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </template>
          </template>
        </div>
      </div>
    </Teleport>
  </div>
</template>

<script setup lang="ts">
import { historyPrice, type HistoryResult } from '@aim/core'

// Staff only (the car page shows it only to staff, and the database lets only them and entitled dealers read sold results).
const props = defineProps<{ car: any; rec: { price_jpy: number; low_jpy?: number; high_jpy?: number; sales: number; months?: number } }>()
const db = useDb()
const isOpen = ref(false), loading = ref(false), err = ref('')
const result = ref<HistoryResult | null>(null)
const closer = ref<HTMLButtonElement | null>(null)
const yen = (n: number) => '¥' + Math.round(n).toLocaleString('en-US')
const km = (n: number | null | undefined) => (n == null ? '—' : n.toLocaleString('en-US') + ' km')
const day = (d: string) => new Date(d + 'T12:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })
const rows = computed<any[]>(() => [...((result.value?.used || []) as any[])].sort((a, b) => String(b.auction_date).localeCompare(String(a.auction_date)) || b.price - a.price))
const total = computed(() => rows.value.reduce((a, s) => a + s.price, 0))
const matches = computed(() => {
  const r = result.value, p = props.rec
  return !!r && r.price === p.price_jpy && r.n === p.sales && (p.low_jpy == null || r.low === p.low_jpy) && (p.high_jpy == null || r.high === p.high_jpy)
})

async function show() {
  isOpen.value = true; loading.value = true; err.value = ''
  nextTick(() => closer.value?.focus())
  try {
    const c = props.car, all: any[] = []
    for (let from = 0; ; from += 1000) {
      const { data, error } = await db.from('lot_history').select('id,auction_date,venue,lot_no,brand,model,model_code,mfg_year,mileage_km,color,grade,transmission,sold_price_jpy')
        .eq('brand', c.brand).eq('model', String(c.model).trim()).eq('result', 'sold').gt('sold_price_jpy', 0).gte('mfg_year', c.mfg_year - 1).lte('mfg_year', c.mfg_year + 1).order('id').range(from, from + 999)
      if (error) throw error
      all.push(...((data || []) as any[]).map((s) => ({ ...s, price: Number(s.sold_price_jpy) })))
      if ((data || []).length < 1000) break
    }
    result.value = historyPrice(all, c, undefined, props.rec.months)      // the same period as the page shows
  } catch (e: any) { err.value = 'The sales could not be read: ' + e.message } finally { loading.value = false }
}
</script>

<style scoped>
.open { margin-top: 10px; }
.psbg { position: fixed; inset: 0; z-index: 1000; background: rgba(0, 0, 0, .6); display: grid; place-items: center; padding: 16px; }
.psbox { width: min(1100px, 100%); max-height: calc(100vh - 32px); display: grid; gap: 10px; align-content: start; grid-template-columns: minmax(0, 1fr); overflow: auto; }
.pshead { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; } .pshead h2 { margin: 0 0 2px; }
.sums { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; }
.sums > div { border: 1px solid var(--line); border-radius: 10px; padding: 8px 10px; } .sums span { display: block; font-size: 12px; color: var(--mu); } .sums b { font-size: 18px; }
.sums .lo { border-color: #1f9d5c; } .sums .hi { border-color: #e0533d; }
.scroll { overflow-x: auto; }
table { width: 100%; border-collapse: collapse; font-size: 13px; min-width: 880px; }
th { text-align: left; color: var(--mu); font-weight: 600; font-size: 12px; padding: 7px 8px; border-bottom: 1px solid var(--line); white-space: nowrap; }
td { padding: 8px; border-bottom: 1px solid var(--line); white-space: nowrap; }
th.r, td.r { text-align: right; }
tr.lo td { background: rgba(31, 157, 92, .18); } tr.hi td { background: rgba(224, 83, 61, .18); }
/* one price only: every row is both */
tr.lo.hi td { background: rgba(120, 120, 120, .14); }
.tag { display: inline-block; margin-left: 6px; font-size: 10.5px; font-weight: 800; padding: 2px 6px; border-radius: 999px; color: #fff; } .tlo { background: #1f9d5c; } .thi { background: #e0533d; }
@media (max-width: 560px) { .psbg { padding: 0; } .psbox { max-height: 100vh; height: 100%; border-radius: 0; } .sums b { font-size: 15px; } }
</style>
