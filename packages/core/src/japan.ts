// Japan car files: where a car stands, what the dealer pays, what it cost us. Pure rules, no database.
import { pickRate, type Rate } from './costing.ts'

export const ORDER_STAGES = ['deposit_paid', 'payment_due', 'paid', 'deregistered', 'at_port', 'shipped', 'documents_sent', 'arrived', 'cleared', 'delivered'] as const
export type OrderStage = (typeof ORDER_STAGES)[number]
export const ORDER_STAGE_LABELS: Record<OrderStage, string> = {
  deposit_paid: 'Deposit received', payment_due: 'Payment due', paid: 'Payment received', deregistered: 'Deregistered in Japan', at_port: 'At the port in Japan',
  shipped: 'Shipped', documents_sent: 'Documents sent', arrived: 'Arrived in Malaysia', cleared: 'Cleared customs', delivered: 'Delivered',
}

export const PIPELINE = ['order', 'deposit', 'bidding', 'won', 'balance', 'deregistered', 'port', 'shipped', 'documents', 'closed'] as const
export type PipelineStep = (typeof PIPELINE)[number]

export interface CarFileState {
  result: 'bidding' | 'won' | 'lost' | 'cancelled'
  deposit_jpy?: number | null
  closed_at?: string | null
  source?: string | null
  offer_jpy?: number | null
}

/** PAW-J's own stock, paid for and not sold yet: there is no dealer, so no deposit or balance to wait for. A dealer's price on the file makes it a normal order. */
export const isStockFree = (f: { source?: string | null; offer_jpy?: number | string | null }) => f.source === 'stock' && (f.offer_jpy == null || f.offer_jpy === '')

/** Which boxes of the pipeline are done, and the first one that is not: where the car stands. */
export function pipelineOf(f: CarFileState, stages: Iterable<string>) {
  const has = new Set(stages)
  const done: Record<PipelineStep, boolean> = {
    order: true,
    deposit: has.has('deposit_paid') || (f.deposit_jpy != null && Number(f.deposit_jpy) === 0) || isStockFree(f),
    bidding: f.result === 'won' || f.result === 'lost',
    won: f.result === 'won',
    balance: has.has('paid') || isStockFree(f),
    deregistered: has.has('deregistered'),
    port: has.has('at_port'),
    shipped: has.has('shipped'),
    documents: has.has('documents_sent'),
    closed: !!f.closed_at,
  }
  const ended = !!f.closed_at || f.result === 'lost' || f.result === 'cancelled'
  const now: PipelineStep | null = ended ? null : PIPELINE.find((k) => !done[k]) || null
  return { done, now }
}

export interface CarFileDeal {
  result: CarFileState['result']
  offer_jpy: number | null
  deal_basis: 'bid_plus_fixed' | 'cif'
  sees_won_price: boolean
  won_price_jpy: number | null
}

/** The price of the car to the dealer once won: the winning price if they see it, otherwise their offer. CIF is on top unless their offer included it. */
export function dealerCarPrice(f: CarFileDeal) {
  if (f.result !== 'won') return null
  const price = f.sees_won_price ? f.won_price_jpy : f.offer_jpy
  if (price == null) return null
  return {
    priceJpy: Number(price),
    cifIncluded: !f.sees_won_price && f.deal_basis === 'cif',
    overOffer: !f.sees_won_price && f.won_price_jpy != null && Number(f.won_price_jpy) > Number(price),
  }
}

/** The deposit asked for: a percentage of the offer, or a fixed amount, as agreed with the dealer. */
export function depositJpy(mode: 'percent' | 'fixed', value: number | null, offerJpy: number | null): number | null {
  if (value == null || value < 0) return null
  if (mode === 'fixed') return Math.round(value)
  return offerJpy == null || value > 100 ? null : Math.round((offerJpy * value) / 100)
}

// ── money on one car ──
export interface CarFileMoney extends CarFileDeal {
  cif_charge_jpy?: number | null       // CIF and shipping charged to the dealer; null: not set yet
  inland_charge_jpy?: number | null
  body_markup_jpy?: number | null      // our mark-up on the car
  body_on_top?: boolean                // for a dealer who sees the winning price: charge the mark-up as well
  giveback_jpy?: number | null
}

const num = (v: unknown) => (Number.isFinite(Number(v)) ? Number(v) : 0)
const has = (v: unknown) => v != null && v !== ''

/**
 * What the dealer is charged for this car. The same rules the invoice follows in the database.
 *   offer including CIF, winning price hidden: their offer is everything.
 *   otherwise: the car (winning price if they see it, else their offer) + CIF + inland; the body mark-up only for a dealer who sees the price, and only when switched on.
 * Before the car is won only a hidden-price deal has a known car price. totalJpy is null while anything needed is unknown.
 */
export function dealerBill(f: CarFileMoney) {
  const allIn = !f.sees_won_price && f.deal_basis === 'cif'
  const car = f.sees_won_price ? (f.result === 'won' && has(f.won_price_jpy) ? num(f.won_price_jpy) : null) : has(f.offer_jpy) ? num(f.offer_jpy) : null
  const cif = allIn ? 0 : has(f.cif_charge_jpy) ? num(f.cif_charge_jpy) : null
  const inland = allIn ? 0 : num(f.inland_charge_jpy)
  const body = f.sees_won_price && f.body_on_top ? num(f.body_markup_jpy) : 0
  const discount = car == null ? 0 : Math.min(num(f.giveback_jpy), car)
  return { carJpy: car, cifJpy: cif, inlandJpy: inland, bodyJpy: body, discountJpy: discount, allIn, cifMissing: cif == null,
    totalJpy: car == null || cif == null ? null : car + cif + inland + body - discount }
}

/**
 * The most to bid at auction so that the dealer's offer still covers what comes out of it.
 * Hidden price: our body mark-up is inside their offer. An offer including CIF also has to cover CIF and inland.
 * Rounded down to the auction's ¥5,000 step. null while it cannot be known.
 */
export function carMaxBidJpy(f: CarFileMoney): number | null {
  if (!has(f.offer_jpy)) return null
  let room = num(f.offer_jpy)
  if (!f.sees_won_price || f.body_on_top) room -= num(f.body_markup_jpy)
  if (f.deal_basis === 'cif') {
    if (!has(f.cif_charge_jpy)) return null
    room -= num(f.cif_charge_jpy) + num(f.inland_charge_jpy)
  }
  return room > 0 ? Math.floor(room / 5000) * 5000 : 0
}

export type RefundStatus = 'waiting' | 'returned' | 'lost'
export interface CarCost { amountJpy: number; refundableJpy: number; refundStatus: RefundStatus; confirmed: boolean }

/**
 * The costs of one car. Money that should come back (consumption tax, recycle fee, automobile tax) is not a cost while we wait for it or once it is back.
 * Only what is marked "will not return" counts against the margin.
 */
export function carCosts(wonJpy: number | null, lines: CarCost[]) {
  const back = (s: RefundStatus) => lines.filter((l) => l.refundStatus === s).reduce((t, l) => t + num(l.refundableJpy), 0)
  const waitingJpy = back('waiting'), returnedJpy = back('returned'), lostJpy = back('lost')
  const paidJpy = num(wonJpy) + lines.reduce((t, l) => t + num(l.amountJpy), 0)
  return { paidJpy, costJpy: paidJpy - waitingJpy - returnedJpy, waitingJpy, returnedJpy, lostJpy, estimates: lines.filter((l) => !l.confirmed).length }
}

export interface LogisticsQuote { party: string; inlandJpy: number | null; portJpy: number | null; totalJpy: number; complete: boolean }

/** What it should cost to export a car bought at this auction house through this port: each logistics company side by side (cheapest complete one first), then the fees that do not depend on the company. */
export function exportEstimate(rates: Rate[], house: string | null, port: string | null, today: string) {
  const parties = new Map<string, string>()
  for (const r of rates) if ((r.item_key === 'land_transport' || r.item_key === 'port_charges') && String(r.party || '').trim()) parties.set(String(r.party).trim().toUpperCase(), String(r.party).trim())
  const companies: LogisticsQuote[] = []
  for (const party of parties.values()) {
    const i = pickRate(rates, 'land_transport', house, today, party, port), p = pickRate(rates, 'port_charges', house, today, party, port)
    if (!i && !p) continue
    companies.push({ party, inlandJpy: i ? num(i.amount_jpy) : null, portJpy: p ? num(p.amount_jpy) : null, totalJpy: num(i?.amount_jpy) + num(p?.amount_jpy), complete: !!i && !!p })
  }
  companies.sort((a, b) => Number(b.complete) - Number(a.complete) || a.totalJpy - b.totalJpy || a.party.localeCompare(b.party))
  const fee = (key: string) => { const r = pickRate(rates, key, house, today, null, port); return r ? num(r.amount_jpy) : null }
  const fees = { auction_fee: fee('auction_fee'), deregistration: fee('deregistration'), inspection_attendance: fee('inspection_attendance'), ocean_freight: fee('ocean_freight'), insurance: fee('insurance') }
  const best = companies[0] || null
  const missing = [...(best?.complete ? [] : ['logistics']), ...Object.entries(fees).filter(([, v]) => v == null).map(([k]) => k)]
  return { companies, fees, relistingJpy: fee('relisting'), totalJpy: (best?.totalJpy || 0) + Object.values(fees).reduce<number>((t, v) => t + (v || 0), 0), missing }
}

export interface CifGuideRow { from_jpy?: number | null; to_jpy: number | null; mode: string; value: number; active?: boolean }
/** The guideline CIF for a car at this price, from the CIF rates table. `pct` is set where the table charges a percentage. null: the table has nothing. */
export function cifGuide(rows: CifGuideRow[], priceJpy: number | null): { jpy: number; pct: number | null } | null {
  if (priceJpy == null || !(priceJpy > 0)) return null
  const list = rows.filter((r) => r.active !== false).sort((a, b) => num(a.from_jpy) - num(b.from_jpy))
  const r = list.find((x) => priceJpy >= num(x.from_jpy) && (x.to_jpy == null || priceJpy < num(x.to_jpy)))
  if (!r) return null
  return r.mode === 'percent' ? { jpy: Math.round((priceJpy * num(r.value)) / 100), pct: num(r.value) } : { jpy: num(r.value), pct: null }
}

export interface CarInvoice { total: number | string; status?: string | null }
/**
 * One car's result: what comes in (the invoice once there is one, else what the charges say), what it cost, the margin, and the margin after sales commission.
 * commissionJpy null: not worked out (or not shown to this person), so there is no final margin yet.
 */
export function carResult(f: CarFileMoney, costs: CarCost[], invoice: CarInvoice | null, commissionJpy: number | null) {
  const live = !!invoice && invoice.status !== 'cancelled' && invoice.status !== 'resold'
  const receivedJpy = live ? num(invoice!.total) : f.result !== 'won' ? 0 : dealerBill(f).totalJpy
  const c = carCosts(f.result === 'won' ? num(f.won_price_jpy) : null, costs)
  const marginJpy = receivedJpy == null ? null : receivedJpy - c.costJpy
  return { ...c, receivedJpy, fromInvoice: live, marginJpy, finalJpy: marginJpy == null || commissionJpy == null ? null : marginJpy - commissionJpy }
}

// ── cash flow ──
export interface CashRow {
  kind: 'car' | 'cost' | 'refund' | 'dealer' | 'received'
  dir: 'in' | 'out'
  amount: number
  due: string | null        // YYYY-MM-DD
  paid_on: string | null
}
export type CashBucket = 'overdue' | 'week' | 'next' | 'later' | 'nodate' | 'paid'
export const CASH_BUCKETS: CashBucket[] = ['overdue', 'week', 'next', 'later', 'nodate', 'paid']
const addDays = (day: string, n: number) => new Date(Date.parse(day + 'T00:00:00Z') + n * 86_400_000).toISOString().slice(0, 10)

/** Where one payment belongs: weeks run Monday to Sunday. */
export function cashBucket(r: CashRow, today: string): CashBucket {
  if (r.paid_on) return 'paid'
  if (!r.due) return 'nodate'
  if (r.due < today) return 'overdue'
  const sunday = addDays(today, (7 - new Date(today + 'T00:00:00Z').getUTCDay()) % 7)
  return r.due <= sunday ? 'week' : r.due <= addDays(sunday, 7) ? 'next' : 'later'
}

/** The tiles: expected in and out from today to 30 days ahead, what is overdue, and what has no date yet. */
export function cashTotals(rows: CashRow[], today: string) {
  const t = { in30: 0, out30: 0, overdue: 0, overdueIn: 0, overdueOut: 0, noDateIn: 0, noDateOut: 0 }
  const end = addDays(today, 30)
  for (const r of rows) {
    if (r.paid_on) continue
    const a = num(r.amount)
    if (!r.due) { if (r.dir === 'in') t.noDateIn += a; else t.noDateOut += a }
    else if (r.due < today) { t.overdue++; if (r.dir === 'in') t.overdueIn += a; else t.overdueOut += a }
    else if (r.due <= end) { if (r.dir === 'in') t.in30 += a; else t.out30 += a }
  }
  return t
}

/** A shipment date: exact, only the month, or not known. */
export function shipDate(day: string | null | undefined, monthOnly: boolean | undefined, locale = 'en-GB') {
  if (!day) return null
  return new Date(day + 'T00:00:00Z').toLocaleDateString(locale, monthOnly ? { month: 'long', year: 'numeric', timeZone: 'UTC' } : { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })
}
