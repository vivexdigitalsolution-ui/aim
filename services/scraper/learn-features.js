'use strict'

/**
 * learn-features.js — fills the feature dictionary from the features ALREADY saved on cars. No Claude request, no cost.
 * (New readings add their words by themselves: see enrich.js.)
 *
 *   node learn-features.js             only shows what would be added
 *   node learn-features.js --write     saves it (needs supabase/migrations/69 and 70)
 *   --min 2                            a word must be on at least this many cars (default 2: from old readings, one car alone is often a slip)
 */

const supabase = require('./lib/db')
const { withPaid } = require('./lib/paid')
const { loadRef } = require('./lib/ref')

const arg = (n) => { const i = process.argv.indexOf(n); return i > -1 ? process.argv[i + 1] : null }
const MIN = Math.max(1, parseInt(arg('--min') || '2', 10) || 2)
const WRITE = process.argv.includes('--write')

async function pages(table, cols, orders) {
  const out = []
  for (let from = 0; ; from += 1000) {
    let q = supabase.from(table).select(cols)
    for (const o of orders) q = q.order(o)
    const { data, error } = await q.range(from, from + 999)
    if (error) throw new Error(`${table}: ${error.message}`)
    out.push(...data)
    if (data.length < 1000) return out
  }
}

/** the words worth learning from saved features: for each, the cars it is on and the name most often given */
function candidates(C, saved, min) {
  const words = new Map()
  for (const s of saved) {
    if (!String(s.key).startsWith('x:')) continue
    const w = C.learnableWord(s.evidence, s.label)
    if (!w) continue
    const e = words.get(w.word) || { cars: new Set(), names: new Map() }
    e.cars.add(s.car)
    const n = e.names.get(w.key) || { ...w, n: 0 }
    n.n++; e.names.set(w.key, n); words.set(w.word, e)
  }
  return [...words.values()].filter((e) => e.cars.size >= min)
    .map((e) => { const { n, ...best } = [...e.names.values()].sort((a, b) => b.n - a.n)[0]; return { ...best, cars: e.cars.size } })
    .sort((a, b) => b.cars - a.cars || a.word.localeCompare(b.word))
}

async function main() {
  const ref = await loadRef(), C = ref.duty
  const saved = (await pages('lot_features', 'lot_id,key,label,evidence', ['lot_id', 'key'])).map((r) => ({ ...r, car: r.lot_id }))
  for (const o of await withPaid(supabase, 'one_price_lots', await pages('one_price_lots', 'id,features', ['id']))) for (const f of Array.isArray(o.features) ? o.features : []) saved.push({ ...f, car: o.id })
  const known = new Set((ref.dictionary || []).map((d) => d.word))
  const found = candidates(C, saved, MIN).filter((w) => !known.has(w.word))
  console.log(`${found.length} new word(s) on ${MIN} cars or more, from ${saved.length} saved features.`)
  found.slice(0, 60).forEach((w) => console.log(`  ${String(w.cars).padStart(4)}  ${w.word}  =  ${w.label}`))
  if (found.length > 60) console.log(`  ... and ${found.length - 60} more`)
  if (!WRITE) { console.log('\nNothing was saved. To save them: node learn-features.js --write'); return }
  if (!ref.dictionary) { console.log('Run supabase/migrations/69 and 70 (feature dictionary) in the Supabase SQL editor first.'); process.exit(1) }
  let added = 0
  for (let i = 0; i < found.length; i += 200) {
    const rows = found.slice(i, i + 200).map((w) => ({ word: w.word, key: w.key, label: w.label, grp: w.grp || 'Other', confirmed: true }))
    const { error } = await supabase.from('feature_dictionary').upsert(rows, { onConflict: 'word', ignoreDuplicates: true })
    if (error) throw new Error(error.message)
    added += rows.length
  }
  console.log(`\n${added} word(s) saved. Cars read from now on find them by themselves.`)
}

if (require.main === module) main().catch((e) => { console.error(e); process.exit(1) })
module.exports = { candidates }
