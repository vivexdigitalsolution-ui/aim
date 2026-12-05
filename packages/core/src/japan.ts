// Japan car files: where a car stands, and what the dealer pays for it. Pure rules, no database.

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
}

/** Which boxes of the pipeline are done, and the first one that is not: where the car stands. */
export function pipelineOf(f: CarFileState, stages: Iterable<string>) {
  const has = new Set(stages)
  const done: Record<PipelineStep, boolean> = {
    order: true,
    deposit: has.has('deposit_paid') || (f.deposit_jpy != null && Number(f.deposit_jpy) === 0),
    bidding: f.result === 'won' || f.result === 'lost',
    won: f.result === 'won',
    balance: has.has('paid'),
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
