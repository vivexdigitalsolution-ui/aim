// The recommended (history) price: what cars LIKE THIS ONE sold for. Like for like, agreed 30 Nov 2026.
// The database function recommended_bid (supabase/migrations/67) follows the same steps: change both together.
//   1. ALWAYS the same: make (the caller's sales are of this make), the whole model name with its trim ("N-BOX G" is not "N-BOX CUSTOM L"),
//      the chassis code and the exact auction score (4.5B is not 4.5A or 5A). Never another trim or score.
//   2. Recent first: the sales of the last 1 month; only when there is none, the last 2 months, then 3, and so on.
//   3. Year: the same year when there are at least 3 such sales, otherwise 1 year either side.
//   4. Mileage: the sales within 20,000 km, when at least 3 of them remain.
//   5. Colour: then the sales of the same colour, when at least 3 of them remain.
//   The lowest and highest price are those of the very sales the average is made of.
//   1 or 2 sales still give a price, marked "few sales". No sale: no price ("no comparable sales").
// What was changed on a car (body kit and so on) is not saved with past sales, so it cannot be compared.

export interface HistorySale { grade: string | null; price: number; model?: string | null; model_code?: string | null; mfg_year?: number | null; mileage_km?: number | null; color?: string | null; auction_date?: string | null }
export interface HistoryCar { model: string | null; grade: string | null; model_code?: string | null; mfg_year?: number | null; mileage_km?: number | null; color?: string | null }
export interface HistoryResult { price: number; low: number; high: number; n: number; months: number; basis: string; few: boolean; used: HistorySale[] }

/** `grade` of a bidding car and of a past sale is the auction score: "4.5B" = score 4.5, interior B. */
export function gradeParts(g: string | null | undefined): { main: string; letter: string } | null {
  const m = String(g || '').trim().toUpperCase().match(/^(\d+(?:\.\d+)?|[A-Z]{1,2}?)\s*([A-D])?$/)
  return m ? { main: m[1]!, letter: m[2] || '' } : null
}

const core = (c: string | null | undefined) => String(c || '').toUpperCase().replace(/^[0-9A-Z]{2,4}-/, '').replace(/[^A-Z0-9]/g, '')
const nameKey = (s: string | null | undefined) => String(s || '').trim().toUpperCase()
// the sheets write one colour with and without spaces ("ク　ロ", "クロ")
const colourKey = (s: string | null | undefined) => String(s || '').normalize('NFKC').toUpperCase().replace(/\s+/g, '')
// the average is rounded UP to the next ¥5,000: a bid in the auction moves in ¥5,000 steps
export const BID_STEP = 5000
export const KM_RANGE = 20000
const ENOUGH = 3, FEW = 2
const avg = (v: number[]) => Math.ceil(v.reduce((a, b) => a + b, 0) / v.length / BID_STEP) * BID_STEP

/** The day `months` before `day` (YYYY-MM-DD), as the database counts it: 31 March less 1 month is 28 or 29 February. */
export function monthsBefore(day: string, months: number): string {
  const [y, m, d] = day.split('-').map(Number) as [number, number, number]
  const first = new Date(Date.UTC(y, m - 1 - months, 1))
  const last = new Date(Date.UTC(first.getUTCFullYear(), first.getUTCMonth() + 1, 0)).getUTCDate()
  first.setUTCDate(Math.min(d, last))
  return first.toISOString().slice(0, 10)
}
/** auction days are Japan days */
const japanToday = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(0, 10)

/** @param sales sold results of the car's make (any models and years: they are narrowed here) */
export function historyPrice(sales: HistorySale[], car: HistoryCar, today: string = japanToday(), period?: number | null): HistoryResult | null {
  const score = gradeParts(car.grade), name = nameKey(car.model), year = car.mfg_year, code = core(car.model_code)
  // "OTHERS" is not one trim but all the unnamed ones: nothing in it is like for like
  if (!score || !name || !year || /(^|\s)(OTHERS?|その他)$/.test(name)) return null
  let set = sales.filter((s) => {
    const g = gradeParts(s.grade)
    return s.price > 0 && !!g && g.main === score.main && g.letter === score.letter && nameKey(s.model) === name && core(s.model_code) === code && !!s.mfg_year && Math.abs(s.mfg_year - year) <= 1
  })
  if (!set.length) return null
  // the shortest stretch of whole months, counted back from today, that holds a matching sale (a sale without a date is in none)
  set = set.filter((s) => !!s.auction_date)
  if (!set.length) return null
  const newest = set.reduce((a, s) => (String(s.auction_date) > a ? String(s.auction_date) : a), '')
  // `period`: the number of months the user chose; without it, the shortest one that holds a sale
  let months = period || 1
  while (!period && months < 60 && newest < monthsBefore(today, months)) months++
  const since = monthsBefore(today, months)
  set = set.filter((s) => String(s.auction_date) >= since)
  if (!set.length) return null
  const tags: string[] = [months === 1 ? 'last month' : `last ${months} months`]
  const sameYear = set.filter((s) => s.mfg_year === year)
  if (sameYear.length >= ENOUGH) set = sameYear
  const km = car.mileage_km
  if (km != null) {
    const near = set.filter((s) => s.mileage_km != null && Math.abs(s.mileage_km - km) <= KM_RANGE)
    if (near.length >= ENOUGH) { set = near; tags.push('similar mileage') }
  }
  const colour = colourKey(car.color)
  if (colour) {
    const same = set.filter((s) => colourKey(s.color) === colour)
    if (same.length >= ENOUGH) { set = same; tags.push('same colour') }
  }
  const years = set.map((s) => s.mfg_year!), from = Math.min(...years), to = Math.max(...years)
  const n = set.length
  const basis = [`${n} sale${n === 1 ? '' : 's'}`, String(car.model).trim(), from === to ? String(from) : `${from}–${to}`, score.main + score.letter, ...tags].join(' · ')
  const prices = set.map((s) => s.price)
  return { price: avg(prices), low: Math.min(...prices), high: Math.max(...prices), n, months, basis, few: n <= FEW, used: set }
}
