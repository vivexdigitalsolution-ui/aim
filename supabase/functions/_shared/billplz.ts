// The payment logic, kept apart from the web handlers so it can be tested with a pretend database and a pretend Billplz.
// Rules (from the build plan): a message must be signed; the server asks Billplz itself whether the bill is paid and for how much
// (a forged message cannot grant anything); the amount must match; one payment is applied once; a missing key means "refuse".
import { verifySignature } from './signature.ts'

export type Env = (name: string) => string | undefined
export interface Merchant { name: string; secret: string; collection: string; xsig: string; base: string }
type Json = Record<string, unknown>
export interface Admin {
  rpc: (fn: string, args: Json) => PromiseLike<{ data: any; error: { message: string } | null }>
  from: (table: string) => any
}
export type Fetch = (url: string, init?: any) => Promise<{ ok: boolean; status: number; json: () => Promise<any> }>

/** The apps a payment may come from, and where the dealer returns to. */
export const RETURN_ORIGINS = ['https://aim.carznexus.com', 'https://partner.paw-j.com']

const clean = (s: string) => s.toUpperCase().replace(/[^A-Z0-9]/g, '')

/** Which company's Billplz account takes this app's payments. BILLPLZ_MERCHANT_AIM / _LITE, else BILLPLZ_DEFAULT_MERCHANT, else PUBLICGO. */
export function merchantFor(app: string, env: Env): string {
  return clean(env('BILLPLZ_MERCHANT_' + clean(app)) || env('BILLPLZ_DEFAULT_MERCHANT') || 'PUBLICGO')
}

/** Null when any of the four settings is missing: online payment is then refused, never half-working. */
export function merchantConfig(name: string, env: Env): Merchant | null {
  const m = clean(name)
  const secret = env(`BILLPLZ_${m}_SECRET_KEY`), collection = env(`BILLPLZ_${m}_COLLECTION_ID`), xsig = env(`BILLPLZ_${m}_XSIGNATURE_KEY`), base = env('BILLPLZ_API_BASE')
  if (!secret || !collection || !xsig || !base) return null
  return { name: m, secret: secret.trim(), collection: collection.trim(), xsig: xsig.trim(), base: base.trim().replace(/\/+$/, '') }
}

const basic = (secret: string) => 'Basic ' + btoa(secret + ':')

export async function billplzCreate(f: Fetch, c: Merchant, p: { name: string; email: string; cents: number; description: string; callback: string; redirect: string; ref: string }) {
  const body = new URLSearchParams({
    collection_id: c.collection, email: p.email, name: p.name.slice(0, 100), amount: String(p.cents), description: p.description.slice(0, 200),
    callback_url: p.callback, redirect_url: p.redirect, reference_1_label: 'Dealer', reference_1: p.ref,
  })
  const r = await f(`${c.base}/v3/bills`, { method: 'POST', headers: { Authorization: basic(c.secret), 'Content-Type': 'application/x-www-form-urlencoded' }, body: body.toString() })
  const j = await r.json().catch(() => ({}))
  if (!r.ok || !j?.id || !j?.url) throw new Error('Billplz did not make the bill' + (j?.error?.message ? ': ' + [].concat(j.error.message).join(', ') : ` (${r.status})`))
  return { id: String(j.id), url: String(j.url) }
}

export async function billplzGet(f: Fetch, c: Merchant, id: string) {
  const r = await f(`${c.base}/v3/bills/${encodeURIComponent(id)}`, { headers: { Authorization: basic(c.secret) } })
  const j = await r.json().catch(() => ({}))
  if (!r.ok || !j?.id) throw new Error(`Billplz could not tell the bill's state (${r.status})`)
  return j as { id: string; collection_id: string; paid: boolean | string; state: string; amount: number | string; paid_amount?: number | string }
}

export interface Settled { state: 'applied' | 'review' | 'unpaid' | 'unknown'; to?: string; error?: string }

/** Asks Billplz for the truth about one bill and, if it is paid, applies it once. Used by the callback AND by the dealer's return page. */
export async function settleBill(o: { admin: Admin; fetchFn: Fetch; env: Env; billId: string; source: string; ownerId?: string }): Promise<Settled> {
  const { data: row } = await o.admin.from('online_payments').select('ap_id, merchant, amount, status').eq('bill_id', o.billId).maybeSingle()
  if (!row) return { state: 'unknown' }
  if (o.ownerId && row.ap_id !== o.ownerId) return { state: 'unknown' }                      // a dealer can only ask about their own bill
  if (row.status === 'applied' || row.status === 'done') return { state: 'applied' }
  if (row.status === 'review') return { state: 'review' }
  const c = merchantConfig(row.merchant, o.env)
  if (!c) throw new Error('Online payment is not set up on the server')
  const bill = await billplzGet(o.fetchFn, c, o.billId)
  if (String(bill.collection_id) !== c.collection) {
    await o.admin.rpc('online_log', { p_bill: o.billId, p_key: `${o.source}:wrongcollection:${o.billId}`, p_source: o.source, p_ok: false, p_note: 'The bill is in another collection', p_payload: { collection: bill.collection_id } })
    return { state: 'unknown' }
  }
  const paid = bill.paid === true || bill.paid === 'true' || bill.state === 'paid'
  if (!paid) return { state: 'unpaid' }
  const cents = Number(bill.paid_amount ?? bill.amount)
  const { data, error } = await o.admin.rpc('online_apply', { p_bill: o.billId, p_paid_cents: Number.isFinite(cents) ? cents : null })
  if (error) throw new Error(error.message)
  return { state: data?.state === 'applied' ? 'applied' : data?.state === 'review' ? 'review' : 'unknown', to: data?.to, error: data?.error }
}

/** The callback Billplz sends to us after a payment. Returns the HTTP status to answer with. */
export async function handleCallback(o: { admin: Admin; fetchFn: Fetch; env: Env; params: Record<string, string> }): Promise<{ status: number; text: string }> {
  const billId = o.params['id'] || ''
  if (!billId) return { status: 400, text: 'no bill' }
  const { data: row } = await o.admin.from('online_payments').select('merchant').eq('bill_id', billId).maybeSingle()
  if (!row) return { status: 200, text: 'ok' }                                               // not ours: nothing to do, and no reason for Billplz to retry
  const c = merchantConfig(row.merchant, o.env)
  if (!c) return { status: 500, text: 'not set up' }                                         // 5xx: Billplz tries again later
  if (!(await verifySignature(o.params, c.xsig))) return { status: 401, text: 'bad signature' }
  const key = `callback:${billId}:${o.params['state'] || ''}:${o.params['paid_at'] || ''}:${o.params['transaction_id'] || ''}`
  const { data: fresh } = await o.admin.rpc('online_log', { p_bill: billId, p_key: key, p_source: 'callback', p_ok: true, p_note: `state ${o.params['state'] || '?'}, paid ${o.params['paid'] || '?'}`, p_payload: o.params })
  void fresh                                                                                 // a repeat is harmless: settling is once-only anyway
  try {
    await settleBill({ admin: o.admin, fetchFn: o.fetchFn, env: o.env, billId, source: 'callback' })
  } catch (e) {
    return { status: 500, text: 'try again' }
  }
  return { status: 200, text: 'ok' }
}

/** A dealer starts paying: works out the price in the database, makes the bill at Billplz, records it, and gives back the page to pay on. */
export async function createCheckout(o: { admin: Admin; fetchFn: Fetch; env: Env; userId: string; plan: string; period: string; app: string; origin: string; callbackUrl: string })
  : Promise<{ ok: true; url: string; amount: number } | { ok: false; status: number; error: string }> {
  if (!RETURN_ORIGINS.includes(o.origin)) return { ok: false, status: 400, error: 'This app cannot take payments' }
  if (!['member', 'partner'].includes(o.plan) || !['month', 'year'].includes(o.period)) return { ok: false, status: 400, error: 'Choose a plan and monthly or yearly' }
  const c = merchantConfig(merchantFor(o.app, o.env), o.env)
  if (!c) return { ok: false, status: 503, error: 'Online payment is not set up yet. Please ask us on WhatsApp.' }
  const prep = await o.admin.rpc('online_prepare', { p_ap: o.userId, p_plan: o.plan, p_period: o.period })
  if (prep.error) return { ok: false, status: 400, error: prep.error.message }
  const q = prep.data as { amount: number; offer: boolean; name: string; email: string }
  const amount = Number(q.amount)
  if (!(amount > 0) || !q.email) return { ok: false, status: 400, error: 'This payment cannot be made online. Please ask us on WhatsApp.' }
  const planRow = await o.admin.from('plans').select('name').eq('id', o.plan).maybeSingle()
  const planName = planRow?.data?.name || o.plan
  let bill
  try {
    bill = await billplzCreate(o.fetchFn, c, {
      name: q.name || 'Dealer', email: q.email, cents: Math.round(amount * 100), callback: o.callbackUrl, redirect: `${o.origin}/my-plan?pay=back`,
      description: `${planName} membership, ${o.period === 'year' ? '1 year' : Number(q.months) > 1 ? `${q.months} months` : '1 month'}${q.offer ? ' (launch offer)' : ''}`, ref: o.userId.slice(0, 8),
    })
  } catch (e) {
    return { ok: false, status: 502, error: (e as Error).message }
  }
  const rec = await o.admin.rpc('online_record', { p_ap: o.userId, p_plan: o.plan, p_period: o.period, p_merchant: c.name, p_bill: bill.id, p_url: bill.url, p_amount: amount, p_offer: !!q.offer })
  if (rec.error) return { ok: false, status: 500, error: 'The bill was made but could not be saved. Please tell us.' }
  return { ok: true, url: bill.url, amount }
}
