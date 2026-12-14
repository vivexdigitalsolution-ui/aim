'use strict'

/**
 * docket-groups.js — English names for USS grades, and the dockets staff chose for a group of the same car.
 * No Claude calls, so it costs nothing.
 *
 *   names  a grade written in Japanese gets its English name (core translateGrade, checked against USS's own English names)
 *   seed   (only with --seed) the dockets staff already confirmed for one car become the choice for its group (never over a group choice)
 *   apply  open cars of a chosen group get the docket and the duty. A car with its own choice is left alone.
 *
 *   node docket-groups.js            show what would change (nothing written)
 *   node docket-groups.js --write    save it
 *   node docket-groups.js --seed     also the earlier confirmations (add --write to save); needed once, after database update 150
 *   node docket-groups.js --list     also list the names that stay in Japanese
 */

require('dotenv').config()
const supabase = require('./lib/db')
const { loadRef } = require('./lib/ref')
const { priceLot } = require('./lib/enrich')

const WRITE = process.argv.includes('--write')

async function all(build) {
  const out = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999)
    if (error) throw error
    out.push(...data)
    if (data.length < 1000) return out
  }
}
const ok = (r) => { if (r.error) throw new Error(r.error.message); return r }

async function names(C, ready) {
  const cars = await all(() => supabase.from('one_price_lots').select(ready ? 'id,maker_code,car_code,grade,grade_ja' : 'id,maker_code,car_code,grade').order('id'))
  const english = new Map()
  for (const g of await all(() => supabase.from('scraper_grades').select('maker_code,car_code,name').order('maker_code').order('car_code').order('name'))) {
    const k = g.maker_code + '|' + g.car_code
    if (!english.has(k)) english.set(k, [])
    english.get(k).push(g.name)
  }
  const saved = new Map()
  if (ready) for (const n of await all(() => supabase.from('grade_names').select('maker_code,car_code,ja,en').order('maker_code').order('car_code').order('ja'))) saved.set([n.maker_code, n.car_code, n.ja].join('|'), n.en)

  const todo = new Map()      // one per model and Japanese name that still shows Japanese
  for (const c of cars) {
    if (!c.maker_code || !c.car_code || !C.hasJapanese(c.grade)) continue
    const k = [c.maker_code, c.car_code, c.grade].join('|')
    if (!todo.has(k)) todo.set(k, { maker_code: c.maker_code, car_code: c.car_code, ja: c.grade, n: 0 })
    todo.get(k).n++
  }
  const done = [], left = []
  for (const [k, t] of todo) {
    const en = saved.get(k) || C.translateGrade(t.ja, english.get(t.maker_code + '|' + t.car_code) || [])
    if (en) done.push({ ...t, en, fresh: !saved.has(k) })
    else left.push(t)
  }
  const cnt = (a) => a.reduce((s, t) => s + t.n, 0)
  console.log(`Grade names: ${cnt(done)} car(s) get English (${done.length} names), ${cnt(left)} car(s) stay Japanese (${left.length} names)`)
  if (process.argv.includes('--list')) {
    for (const t of done.slice().sort((a, b) => b.n - a.n).slice(0, 80)) console.log(`   ${t.ja} -> ${t.en} (${t.n})`)
    console.log('   -- stay Japanese --'); for (const t of left.sort((a, b) => b.n - a.n)) console.log(`   ${t.ja} (${t.n})`)
  }
  if (!WRITE || !ready) return      // never change a grade before there is somewhere to keep the Japanese
  const fresh = done.filter((t) => t.fresh).map((t) => ({ maker_code: t.maker_code, car_code: t.car_code, ja: t.ja, en: t.en, how: 'auto' }))
  for (let i = 0; i < fresh.length; i += 500) ok(await supabase.from('grade_names').upsert(fresh.slice(i, i + 500), { onConflict: 'maker_code,car_code,ja', ignoreDuplicates: true }))
  for (const t of done) ok(await supabase.from('one_price_lots').update({ grade: t.en }).eq('maker_code', t.maker_code).eq('car_code', t.car_code).eq('grade', t.ja))
}

/** Open USS cars of both kinds, each with its group key. */
async function openCars(C) {
  const now = new Date().toISOString()
  const bid = await all(() => supabase.from('lots').select('id,source,brand,model,model_family,maker_code,car_code,model_code,engine_cc,transmission,seats,mfg_year,mfg_month,first_reg_month,vehicle_type').eq('source', 'uss').gt('bid_deadline', now).order('id'))
  const op = await all(() => supabase.from('one_price_lots').select('id,source,brand,model,grade,maker_code,car_code,model_code,engine_cc,transmission,mfg_year,mfg_month,first_reg_month,vehicle_type,docket_id,docket_status,docket_reason,duty_myr').eq('source', 'uss').gt('deadline', now).order('id'))
  return [...bid.map((c) => ({ ...c, kind: 'bid', key: C.lotGroupKey(c) })), ...op.map((c) => ({ ...c, kind: 'op', key: C.onePriceGroupKey(c) }))].filter((c) => c.key)
}

async function seed(C, cars) {
  const conf = ok(await supabase.from('docket_confirmations').select('key,docket_id,confirmed_by,confirmed_at,example_lot').order('confirmed_at')).data
  const have = new Set(ok(await supabase.from('docket_groups').select('key')).data.map((g) => g.key))
  const byId = new Map(cars.filter((c) => c.kind === 'bid').map((c) => [c.id, c]))
  const rows = new Map()
  let found = 0
  for (const r of conf) {
    let car = byId.get(r.example_lot)
    if (!car && r.example_lot) {
      const l = ok(await supabase.from('lots').select('source,brand,model,model_family,maker_code,car_code,model_code,engine_cc,transmission').eq('id', r.example_lot).maybeSingle()).data
      if (l) car = { ...l, key: C.lotGroupKey(l) }
    }
    // most example cars have closed and gone: any open car that the saved choice fits gives the group
    const same = car ? [car] : cars.filter((c) => c.kind === 'bid' && C.confirmKey(c) === r.key)
    if (same.some((c) => c.key)) found++
    for (const c of same) if (c.key && !have.has(c.key)) rows.set(c.key, { key: c.key, docket_id: r.docket_id, maker_code: c.maker_code, car_code: c.car_code, label: `${c.brand} ${c.model}`, chosen_by: r.confirmed_by, chosen_at: r.confirmed_at })
  }
  console.log(`Saved choices: ${found} of ${conf.length} earlier confirmations have a matching car, giving ${rows.size} new group choice(s)`)
  if (WRITE && rows.size) ok(await supabase.from('docket_groups').upsert([...rows.values()], { onConflict: 'key', ignoreDuplicates: true }))
  return [...rows.values()]
}

async function apply(C, ref, cars, added) {
  // `added`: the choices just seeded, so a preview shows what they would do before anything is saved
  const groups = new Map([...added, ...ok(await supabase.from('docket_groups').select('key,docket_id')).data].map((g) => [g.key, g.docket_id]))
  const dockets = new Map(ref.dockets.map((d) => [d.id, d]))
  const mine = cars.filter((c) => groups.has(c.key) && dockets.has(groups.get(c.key)))
  const decided = new Map()
  const ids = mine.filter((c) => c.kind === 'bid').map((c) => c.id)
  for (let i = 0; i < ids.length; i += 200) for (const d of ok(await supabase.from('lot_docket_decisions').select('lot_id,docket_id,reason').in('lot_id', ids.slice(i, i + 200))).data) decided.set(d.lot_id, d)
  const costs = new Map()
  for (let i = 0; i < ids.length; i += 200) for (const d of ok(await supabase.from('lot_costs').select('lot_id,docket_id').in('lot_id', ids.slice(i, i + 200))).data) costs.set(d.lot_id, d.docket_id)
  let changed = 0, own = 0
  for (const c of mine) {
    const want = groups.get(c.key)
    const was = c.kind === 'bid' ? decided.get(c.id) : { docket_id: c.docket_id, reason: c.docket_reason }
    if (was && C.isOwnChoice(was.reason)) { own++; continue }
    if (was?.reason === C.GROUP_REASON && was.docket_id === want && (c.kind === 'bid' ? costs.get(c.id) === want : c.duty_myr != null)) continue
    const { cost } = priceLot({ lot: c, code: c.model_code, regYear: c.mfg_year, regMonth: c.mfg_month || c.first_reg_month, ref, decision: { status: 'confirmed', docket: dockets.get(want), reason: C.GROUP_REASON } })
    changed++
    if (!WRITE) continue
    if (c.kind === 'op') {
      ok(await supabase.from('one_price_lots').update({ docket_id: want, docket_status: 'confirmed', docket_reason: C.GROUP_REASON, age_months: cost?.age_months ?? null, duty_myr: cost?.duty_myr ?? null, duty_after_matang_myr: cost?.duty_after_matang_myr ?? null, matang_from: cost?.matang_from ?? null }).eq('id', c.id))
    } else {
      ok(await supabase.from('lot_docket_decisions').upsert({ lot_id: c.id, status: 'confirmed', docket_id: want, reason: C.GROUP_REASON, decided_at: new Date().toISOString() }, { onConflict: 'lot_id' }))
      if (cost) ok(await supabase.from('lot_costs').upsert({ lot_id: c.id, ...cost, updated_at: new Date().toISOString() }, { onConflict: 'lot_id' }))
      else ok(await supabase.from('lot_costs').delete().eq('lot_id', c.id))
    }
  }
  console.log(`Group dockets: ${groups.size} group(s), ${mine.length} open car(s) in them, ${changed} ${WRITE ? 'updated' : 'to update'}, ${own} keep their own docket`)
}

async function main() {
  const ref = await loadRef()
  const C = ref.duty
  const ready = !(await supabase.from('docket_groups').select('key').limit(1)).error && !(await supabase.from('one_price_lots').select('grade_ja').limit(1)).error
  if (!ready) console.log('Migration 150 is not run yet: only the grade names can be previewed.')
  await names(C, ready)
  if (!ready) return
  const cars = await openCars(C)
  const added = process.argv.includes('--seed') ? await seed(C, cars) : []      // once only: a choice staff stop later must not come back with the daily run
  await apply(C, ref, cars, added)
  if (!WRITE) console.log('Nothing written. Add --write to save.')
}

main().catch((e) => { console.error(e.message); process.exit(1) })
