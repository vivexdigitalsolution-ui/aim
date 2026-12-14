// Distributor and marketing accounts use the dealer screens to show a customer, on the real live cars.
// Everything they "do" (bid, buy, watch, lists, requests) is PRACTICE: kept in this browser only, never sent.
// All of it goes through this one gate around the database client, so the dealer screens need no special code.
// Any other write from such an account is refused here (and the database refuses it too, migration 149).
import type { SupabaseClient } from '@supabase/supabase-js'

export const DEMO_ROLES = ['distributor', 'marketing']
export const DEMO_TRACK = ['Bid placed', 'Won', 'Paid', 'Shipped', 'Arrived', 'Delivered']
const STAGES = ['paid', 'shipped', 'arrived', 'delivered']      // the order stages of steps 2 to 5

export interface DemoItem { id: string; kind: 'bid' | 'one_price' | 'stock'; ref: string; max_bid_jpy: number; note: string | null; step: number; created_at: string; decided_at: string | null; car: Record<string, any> }
interface Store { items: DemoItem[]; t: Record<string, any[]>; fees: { port_myr: number | null; inland_myr: number | null; ap_fee_myr: number | null } | null }

const KEY = (uid: string) => 'aim-demo-' + uid
const read = (uid: string): Store => {
  try { const s = JSON.parse(localStorage.getItem(KEY(uid)) || 'null'); if (s) return { items: s.items || [], t: s.t || {}, fees: s.fees || null } } catch { /* start clean */ }
  return { items: [], t: {}, fees: null }
}
const write = (uid: string, s: Store) => { try { localStorage.setItem(KEY(uid), JSON.stringify(s)) } catch { throw new Error('This browser cannot keep practice items (private window?).') } }
export const clearDemo = (uid: string) => { try { localStorage.removeItem(KEY(uid)) } catch { /* nothing kept */ } }
const newId = () => (globalThis.crypto?.randomUUID?.() ?? 'd' + Date.now() + Math.random().toString(16).slice(2))
const now = () => new Date().toISOString()

function note(s: Store, uid: string, title: string, kind: string) {
  (s.t.notifications ||= []).push({ id: newId(), user_id: uid, title, body: 'Practice only. Nothing was sent.', kind, link: '/orders', read_at: null, created_at: now() })
}
const carName = (i: DemoItem) => [i.car.brand, i.car.model].filter(Boolean).join(' ')

/** Move one practice item to its next step; after Delivered it starts again. */
export function demoNext(uid: string, id: string) {
  const s = read(uid), i = s.items.find((x) => x.id === id)
  if (!i) return
  i.step = i.step >= DEMO_TRACK.length - 1 ? 0 : i.step + 1
  i.decided_at = i.step ? now() : null
  if (i.step) note(s, uid, `Practice: ${carName(i)} – ${DEMO_TRACK[i.step]}`, i.step === 1 ? 'bid_won' : 'new_bid')
  write(uid, s)
}

// rows that are worked out from the practice items, in the shape the screens read from the database
const DERIVED: Record<string, (s: Store) => any[]> = {
  order_updates: (s) => s.items.flatMap((i) => STAGES.slice(0, Math.max(0, i.step - 1)).map((stage, n) => ({ id: i.id + stage, bid_id: i.id, stage, note: null, created_at: new Date(new Date(i.decided_at || i.created_at).getTime() - (i.step - 2 - n) * 1000).toISOString() }))),
  one_price_buys: (s) => s.items.filter((i) => i.kind === 'one_price').map((i) => ({ id: i.id, one_price_id: i.ref, status: i.step ? 'confirmed' : 'to_buy', team_note: 'Practice only', created_at: i.created_at })),
  stock_requests: (s) => s.items.filter((i) => i.kind === 'stock').map((i) => ({ id: i.id, file_id: i.ref, status: i.step ? 'reserved' : 'open', team_note: 'Practice only', created_at: i.created_at })),
}
// tables a demo account keeps on its own device
const LOCAL = ['watchlist', 'watchlist_one_price', 'saved_preferences', 'preferences', 'buy_lists', 'sourcing_requests', 'notifications', ...Object.keys(DERIVED)]
const DEFAULTS: Record<string, Record<string, any>> = { sourcing_requests: { status: 'open', priority: true } }

/** A small stand-in for the database query of one local table: just what the screens use. */
function localQuery(uid: string, table: string) {
  let op: 'select' | 'insert' | 'update' | 'delete' | 'upsert' = 'select', payload: any = null, conflict = '', one = false, head = false, max: number | null = null
  const where: ((r: any) => boolean)[] = [], sort: [string, boolean][] = []
  const run = () => {
    try {
      const s = read(uid)
      const all = DERIVED[table] ? DERIVED[table](s) : (s.t[table] ||= [])
      const match = (r: any) => where.every((f) => f(r))
      const add = (p: any) => { const row = { id: newId(), created_at: now(), updated_at: now(), ...DEFAULTS[table], ...p }; all.push(row); return row }
      let out: any[] = []
      if (op === 'select') out = all.filter(match)
      else if (DERIVED[table]) return { data: null, error: { message: 'Demo mode: this is not saved.' }, count: null }
      else {
        if (op === 'insert') out = ([] as any[]).concat(payload).map(add)
        else if (op === 'upsert') out = ([] as any[]).concat(payload).map((p) => { const old = conflict ? all.find((r) => conflict.split(',').every((c) => r[c] === p[c])) : all.find((r) => p.id && r.id === p.id); return old ? Object.assign(old, p, { updated_at: now() }) : add(p) })
        else if (op === 'update') { out = all.filter(match); out.forEach((r) => Object.assign(r, payload, { updated_at: now() })) }
        else { out = all.filter(match); s.t[table] = all.filter((r) => !match(r)) }
        write(uid, s)
      }
      for (const [c, asc] of [...sort].reverse()) out = [...out].sort((a, b) => String(a[c] ?? '').localeCompare(String(b[c] ?? '')) * (asc ? 1 : -1))
      const count = out.length
      if (max != null) out = out.slice(0, max)
      return { data: head ? null : one ? out[0] ?? null : out.map((r) => ({ ...r })), error: null, count }
    } catch (e: any) { return { data: null, error: { message: e.message }, count: null } }
  }
  const q: any = {
    select(_cols?: string, o?: { head?: boolean }) { if (o?.head) head = true; return q },
    insert(p: any) { op = 'insert'; payload = p; return q },
    update(p: any) { op = 'update'; payload = p; return q },
    delete() { op = 'delete'; return q },
    upsert(p: any, o?: { onConflict?: string }) { op = 'upsert'; payload = p; conflict = o?.onConflict || ''; return q },
    eq(c: string, v: any) { where.push((r) => r[c] === v); return q },
    in(c: string, v: any[]) { where.push((r) => v.includes(r[c])); return q },
    is(c: string, v: any) { where.push((r) => (r[c] ?? null) === v); return q },
    order(c: string, o?: { ascending?: boolean }) { sort.push([c, o?.ascending !== false]); return q },
    limit(n: number) { max = n; return q },
    maybeSingle() { one = true; return q },
    single() { one = true; return q },
    then(ok: any, bad: any) { return Promise.resolve(run()).then(ok, bad) },
  }
  return q
}

/** A write that a demo account may not make: every further step of the query ends in the same refusal. */
function refused() {
  const result = { data: null, error: { message: 'Demo mode: this is not saved.' }, count: null }
  const q: any = new Proxy({}, { get: (_t, k) => (k === 'then' ? (ok: any, bad: any) => Promise.resolve(result).then(ok, bad) : () => q) })
  return q
}

const fail = (message: string) => ({ data: null, error: { message } })
const done = (data: any = null) => ({ data, error: null })

// the database functions that would save something (or return this account's own orders)
const RPC: Record<string, (real: any, uid: string, a: any) => Promise<{ data: any; error: any }>> = {
  async my_bids(_r, uid) {
    return done(read(uid).items.slice().reverse().map((i) => ({
      id: i.id, lot_id: i.kind === 'bid' ? i.ref : null, status: i.step ? 'won' : 'pending', max_bid_jpy: i.max_bid_jpy, ap_note: i.note, team_note: null,
      created_at: i.created_at, decided_at: i.decided_at, sees_won_price: true, final_price_jpy: i.step ? i.max_bid_jpy : null, your_price_jpy: null, cif_included: false,
      lots: i.car, demo: { kind: i.kind, ref: i.ref, step: i.step },
    })))
  },
  async my_sees_won_price() { return done(true) },
  async place_bid(real, uid, a) {
    const max = Number(a.p_max)
    if (!(max > 0)) return fail('Type your highest bid.')
    const lot = await real.from('lots').select('brand,model,mfg_year,venue,lot_no,photos,bid_deadline').eq('id', a.p_lot).maybeSingle()
    if (lot.error || !lot.data) return fail(lot.error?.message || 'This car is no longer open.')
    if (new Date(lot.data.bid_deadline).getTime() <= Date.now()) return fail('The bid deadline for this car has passed.')
    const s = read(uid), old = s.items.find((i) => i.kind === 'bid' && i.ref === a.p_lot && !i.step)
    if (old) Object.assign(old, { max_bid_jpy: max, note: a.p_note })
    else { const i: DemoItem = { id: newId(), kind: 'bid', ref: a.p_lot, max_bid_jpy: max, note: a.p_note, step: 0, created_at: now(), decided_at: null, car: lot.data }; s.items.push(i); note(s, uid, `Practice bid saved: ${carName(i)}`, 'new_bid') }
    write(uid, s)
    return done()
  },
  async cancel_bid(_r, uid, a) { const s = read(uid); s.items = s.items.filter((i) => i.id !== a.p_bid); write(uid, s); return done() },
  async buy_request(real, uid, a) {
    const c = await real.from('one_price_lots').select('brand,model,mfg_year,venue,photos,price_jpy,deadline').eq('id', a.p_one_price).maybeSingle()
    if (c.error || !c.data) return fail(c.error?.message || 'This car is no longer on sale.')
    return buy(uid, 'one_price', a.p_one_price, a.p_note, c.data)
  },
  async stock_buy_request(real, uid, a) {
    const c = await real.rpc('ready_stock_get', { p_id: a.p_file })
    if (c.error || !c.data) return fail(c.error?.message || 'This car is no longer on sale.')
    return buy(uid, 'stock', a.p_file, a.p_note, c.data)
  },
  async save_my_import_fees(_r, uid, a) {
    const s = read(uid)
    s.fees = a.p_port == null && a.p_inland == null && a.p_ap_fee == null ? null : { port_myr: a.p_port, inland_myr: a.p_inland, ap_fee_myr: a.p_ap_fee }
    write(uid, s)
    return done()
  },
}
function buy(uid: string, kind: 'one_price' | 'stock', ref: string, text: string | null, c: any) {
  const s = read(uid)
  const i: DemoItem = { id: newId(), kind, ref, max_bid_jpy: Number(c.price_jpy) || 0, note: text, step: 0, created_at: now(), decided_at: null, car: { brand: c.brand, model: c.model, mfg_year: c.mfg_year, venue: kind === 'stock' ? 'Ready stock' : c.venue, lot_no: null, photos: c.photos, bid_deadline: c.deadline || null } }
  s.items.push(i); note(s, uid, `Practice buy saved: ${carName(i)}`, 'new_bid'); write(uid, s)
  return Promise.resolve(done())
}

// functions whose answer carries the import fees: a demo account's own figures (saved on the device) go over the team's
const WITH_FEES = ['import_fees', 'import_fees_lite', 'car_duty_reference', 'calculator_reference', 'ap_lot_breakdown']
function ownFees(uid: string, fn: string, data: any) {
  const own = read(uid).fees
  if (!own || !data) return data
  const set = Object.fromEntries(Object.entries(own).filter(([, v]) => v != null))
  return fn.startsWith('import_fees') ? { ...data, mine: own, effective: { ...data.effective, ...set } } : { ...data, ...set }
}

/** The database client, with the practice gate for distributor and marketing accounts. Everyone else is passed straight through. */
export function withDemo(real: SupabaseClient, who: () => { id: string; role: string } | null): SupabaseClient {
  const demo = () => { const p = who(); return p && DEMO_ROLES.includes(p.role) ? p.id : null }
  return new Proxy(real, {
    get(target: any, key) {
      if (key === 'from') return (table: string) => {
        const uid = demo()
        if (!uid) return target.from(table)
        if (LOCAL.includes(table)) return localQuery(uid, table)
        const q = target.from(table)
        if (table === 'profiles') return q      // their own name, phone and notification choices
        return new Proxy(q, { get: (t: any, k) => (['insert', 'update', 'delete', 'upsert'].includes(k as string) ? refused : typeof t[k] === 'function' ? t[k].bind(t) : t[k]) })
      }
      if (key === 'rpc') return (fn: string, args?: any, opts?: any) => {
        const uid = demo()
        if (uid && RPC[fn]) return RPC[fn](target, uid, args || {})
        if (uid && WITH_FEES.includes(fn)) return target.rpc(fn, args, opts).then((r: any) => (r.error ? r : { ...r, data: ownFees(uid, fn, r.data) }))
        return target.rpc(fn, args, opts)
      }
      const v = target[key]
      return typeof v === 'function' ? v.bind(target) : v
    },
  }) as SupabaseClient
}
