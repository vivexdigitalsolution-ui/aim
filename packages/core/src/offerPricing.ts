// The numbers on the offer report's last column. Plain maths, nothing hidden: the reader adds their own margin.
//   Body price            = history price (yen), shown in RM at the rate
//   Agent fee & shipping  = CIF rate table by body price (yen), shown in RM at the rate
//   Import price          = body + agent fee & shipping + duty + port clearance + inland transfer + AP fee (all RM)

export const DEFAULT_PORT_MYR = 2500
export const DEFAULT_INLAND_MYR = 250
export const DEFAULT_AP_FEE_MYR = 10500

/** One row of an own agent fee table: a car priced below `upTo` yen (null = and above) pays `fee` yen, or `fee` % of the car price when `pct`. */
export interface AgentTier { upTo: number | null; fee: number; pct?: boolean }

/** The fee table of the person signed in: their own, or the CIF rates table as staff last saved it. `extraJpy` is added on top (a Free dealer's normal rate); `onePriceJpy` on top again for a One Price car.
 *  `confirmedJpy`: the CIF staff confirmed for this dealer. It takes the place of the table's amount and the extra, except where the table charges a percentage. */
export interface FeeTable { tiers: AgentTier[] | null; extraJpy: number; onePriceJpy?: number; confirmedJpy?: number | null }
let signedIn: FeeTable | null = null
/** Set once after sign-in (and cleared at sign-out), so every price on every screen uses the same table. */
export function setFeeTable(t: FeeTable | null) { signedIn = t }

function bandOf(bodyJpy: number, tiers: AgentTier[]): AgentTier {
  const rows = [...tiers].sort((a, b) => (a.upTo ?? Infinity) - (b.upTo ?? Infinity))
  return rows.find((r) => r.upTo == null || bodyJpy < r.upTo) ?? rows[rows.length - 1]!
}
function fromTiers(bodyJpy: number, tiers: AgentTier[]): number {
  const t = bandOf(bodyJpy, tiers)
  return Math.round(t.pct ? bodyJpy * t.fee / 100 : t.fee)
}

/** Agent fee & shipping (CIF) in yen: the car price in yen decides it. Order of use: `tiers` given by the caller, else the table of the person signed in, else the table written here. */
export function agentFeeJpy(bodyJpy: number, tiers?: AgentTier[] | null, onePrice = false): number {
  if (tiers?.length) return fromTiers(bodyJpy, tiers)
  if (signedIn) {
    const one = onePrice ? Math.round(signedIn.onePriceJpy || 0) : 0
    if (signedIn.confirmedJpy != null && !(signedIn.tiers?.length && bandOf(bodyJpy, signedIn.tiers).pct)) return Math.round(signedIn.confirmedJpy) + one
    return (signedIn.tiers?.length ? fromTiers(bodyJpy, signedIn.tiers) : builtIn(bodyJpy)) + Math.round(signedIn.extraJpy || 0) + one
  }
  return builtIn(bodyJpy)
}

/** Only used before the CIF rates table can be read: Port Klang North & West; 16,000,000 and above = 5% of the car price. */
function builtIn(bodyJpy: number): number {
  if (bodyJpy < 5_000_000) return 250_000
  if (bodyJpy < 8_000_000) return 300_000
  if (bodyJpy < 11_000_000) return 350_000
  if (bodyJpy < 14_000_000) return 400_000
  if (bodyJpy < 16_000_000) return 450_000
  return Math.round(bodyJpy * 0.05)
}

export interface OfferPricing {
  bodyJpy: number | null; bodyMyr: number | null; agentJpy: number | null; agentMyr: number | null; importMyr: number | null
}

export function offerPricing(i: { historyJpy: number | null; rate: number; dutyMyr: number | null; portMyr: number; inlandMyr: number; apFeeMyr: number; agentTiers?: AgentTier[] | null; onePrice?: boolean }): OfferPricing {
  if (!i.historyJpy || !(i.rate > 0)) return { bodyJpy: null, bodyMyr: null, agentJpy: null, agentMyr: null, importMyr: null }
  const agentJpy = agentFeeJpy(i.historyJpy, i.agentTiers, i.onePrice)
  const bodyMyr = Math.round(i.historyJpy * i.rate), agentMyr = Math.round(agentJpy * i.rate)     // whole RM, so the lines add up to the total
  const fees = Math.round(i.portMyr || 0) + Math.round(i.inlandMyr || 0) + Math.round(i.apFeeMyr || 0)
  return { bodyJpy: i.historyJpy, bodyMyr, agentJpy, agentMyr, importMyr: i.dutyMyr != null ? bodyMyr + agentMyr + Math.round(i.dutyMyr) + fees : null }
}

/** A CIF typed over the standard figure, as the one-row table that offerPricing takes. null: nothing typed, the standard figure applies. */
export const typedCif = (jpy: number | null | undefined): AgentTier[] | undefined => (jpy == null || !(jpy >= 0) ? undefined : [{ upTo: null, fee: jpy }])
