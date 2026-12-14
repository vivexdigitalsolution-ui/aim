'use strict'

/**
 * enrich.js — run after a scrape. Fills the gaps on upcoming cars (chassis code, first register month, inspection date, doors, seats,
 * drive, English notes, selling points) by reading each car's auction sheet with Claude, finds the Customs docket, and works out the duty.
 * ONE run does both kinds of car: the bidding cars (table lots) first, then the One price cars (table one_price_lots).
 * A car that was read before is never read again. A One price car that is the same car as an already-read bidding car (same source key)
 * simply gets that bidding car's result copied: no Claude call.
 *
 * A sheet that is handwritten, or a value Claude is not sure of, sets needs_review + review_note on the car: the car page then warns
 * buyers and staff to check the sheet.
 *
 *   node enrich.js                 every car not done yet (max 100 in total)
 *   node enrich.js --limit 6000    more cars in one run (bidding cars first, the rest of the limit goes to One price cars); without it: 100
 *   node enrich.js --only bid      just the bidding cars      (--only oneprice: just the One price cars)
 *   node enrich.js --features      re-read only the cars that have no features read from the sheet (text match only, or none)
 *   node enrich.js --force         redo cars that were already done (the first ones by deadline: add --limit or --model)
 *   node enrich.js --force --model "GT-R"   redo only the cars whose model name contains this text
 *   node enrich.js --source asnet --limit 3   only One price cars from this source (asnet or uss)
 *   node enrich.js --parallel 3    how many cars are read at the same time (default 6, 1 to 12; the cost per car is the same)
 *   node enrich.js --dry           show what it would do, change nothing, no AI call
 *
 * Needs ANTHROPIC_API_KEY in scraper/.env. Without it the run stops before touching anything.
 * Cost: one Claude call per car (sheet picture + text), plus one more to choose the docket when the free rule is not enough.
 */

const supabase = require('./lib/db')
const { withPaid } = require('./lib/paid')
const claude = require('./lib/claude')
const { enrichLot } = require('./lib/enrich')
const { headerZoom } = require('./lib/sheetzoom')
const { saveWords } = require('./lib/learn')
const { loadRef } = require('./lib/ref')
const { saveDecision, hasOwnChoice, saveFeatures } = require('./lib/lotdecision')
const { refreshBatchCopies } = require('./lib/batchcopy')
const { runPool, patiently, cannotUse } = require('./lib/parallel')

const arg = (n) => { const i = process.argv.indexOf(n); return i > -1 ? process.argv[i + 1] : null }
const FEATURES = process.argv.includes('--features')       // re-read only the cars whose features were never read from the sheet picture
const FORCE = process.argv.includes('--force') || FEATURES
const DRY = process.argv.includes('--dry')
const LIMIT = parseInt(arg('--limit') || '100', 10)
const PARALLEL = Math.min(12, Math.max(1, parseInt(arg('--parallel') || process.env.ENRICH_PARALLEL || '6', 10) || 6))      // cars read at the same time
const MODEL = arg('--model')
const SOURCE = (arg('--source') || '').toLowerCase()                          // '' = both; asnet / uss = One price cars of that source only
if (process.argv.includes('--source') && !['asnet', 'uss'].includes(SOURCE)) { console.log('--source needs asnet or uss'); process.exit(1) }
const ONLY = SOURCE ? 'oneprice' : (arg('--only') || '').toLowerCase().replace(/[^a-z]/g, '')       // '' = both
if (ONLY && !['bid', 'oneprice'].includes(ONLY)) { console.log('--only needs bid or oneprice'); process.exit(1) }

// what a read fills in: same column names in lots and one_price_lots
const READ_FIELDS = ['model_code', 'chassis_no', 'first_reg_month', 'mfg_month', 'mfg_year', 'inspection_until', 'doors', 'seats', 'drive', 'fuel', 'steering',
  'sales_points', 'pick_score', 'pick_reason', 'accident', 'inspector_report_en', 'needs_review', 'review_note', 'sheet_info', 'interior_color']

const stats = { done: 0, priced: 0, failed: 0, copied: 0, flagged: 0, words: 0 }
let stop = false

/** The database gives at most 1000 rows for one request: asks again until `limit` rows or no more. The order of `build` must be unique. */
async function upTo(build, limit) {
  const out = []
  while (out.length < limit) {
    const size = Math.min(1000, limit - out.length)
    const { data, error } = await build().range(out.length, out.length + size - 1)
    if (error) throw error
    out.push(...data)
    if (data.length < size) break
  }
  return out
}

// ── bidding cars ──────────────────────────────────────────────────────────────

async function bidLots(limit) {
  const now = new Date().toISOString()
  const build = () => {
    let q = supabase.from('lots').select('*').eq('my_eligible', true).gt('bid_deadline', now).gte('auction_date', require('./lib/cutoff').jstToday()).order('bid_deadline').order('id')
    if (!FORCE) q = q.is('enriched_at', null)
    if (MODEL) q = q.ilike('model', '%' + MODEL + '%')
    if (FEATURES) q = q.not('enriched_at', 'is', null)
    return q
  }
  if (FEATURES) {
    const have = new Set()
    for (let from = 0; ; from += 1000) {
      const f = await supabase.from('lot_features').select('lot_id').neq('evidence', 'text match').order('lot_id').order('key').range(from, from + 999)
      if (f.error) throw f.error
      f.data.forEach((r) => have.add(r.lot_id))
      if (f.data.length < 1000) break
    }
    return (await upTo(build, Infinity)).filter((l) => !have.has(l.id)).slice(0, limit)
  }
  return upTo(build, limit)
}

async function enrichBid(lot, ref) {
  const r = await enrichLot({ lot, ref, ask: claude.ask, imageBlock: claude.imageBlock, zoom: headerZoom })
  const up = await supabase.from('lots').update({ ...r.patch, enriched_at: new Date().toISOString(), enrich_note: r.notes.join('; ') || null }).eq('id', lot.id)
  if (up.error) throw new Error(up.error.message)
  const own = await hasOwnChoice(supabase, ref, lot.id)      // staff chose this car's docket before it was read: it stays
  if (own) { /* the docket and the duty are left alone */ } else if (r.cost) {
    const c = await supabase.from('lot_costs').upsert({ lot_id: lot.id, ...r.cost, updated_at: new Date().toISOString() }, { onConflict: 'lot_id' })
    if (c.error) throw new Error(c.error.message)
    stats.priced++
  } else if (r.decided) await supabase.from('lot_costs').delete().eq('lot_id', lot.id)   // no used docket: no duty either
  if (r.decided && !own) { const e1 = await saveDecision(supabase, lot.id, r.decided); if (e1) console.log('   decision not saved: ' + e1) }
  const e2 = await saveFeatures(supabase, lot.id, r.features || []); if (e2) console.log('   features not saved: ' + e2)
  await refreshBatchCopies(lot.id)
  stats.words += await saveWords(supabase, ref, r.learned)
  return r
}

// ── One price cars ────────────────────────────────────────────────────────────

async function onePriceRows(limit) {
  // open = the offer has not ended, or the car has no end date (ASNET: it is removed once no longer listed). The soonest ending come first.
  const hasSource = !(await supabase.from('one_price_lots').select('source').limit(1)).error      // false until migration 63 has run
  const now = new Date().toISOString()
  const build = () => {
    let q = supabase.from('one_price_lots').select('*')
    q = hasSource ? q.or(`deadline.gt."${now}",and(source.eq.asnet,deadline.is.null)`) : q.gt('deadline', now)
    // an ASNET car waits until the scrape has saved its page's equipment line: its basic equipment comes only from there
    if (hasSource) q = q.or('source.neq.asnet,equipment.not.is.null')
    if (SOURCE) q = q.eq('source', SOURCE)
    q = q.order('deadline', { ascending: true, nullsFirst: false }).order('id')
    if (!FORCE) q = q.is('enriched_at', null)
    if (MODEL) q = q.ilike('model', '%' + MODEL + '%')
    if (FEATURES) q = q.not('enriched_at', 'is', null)
    return q
  }
  if (hasSource) {
    const waiting = await supabase.from('one_price_lots').select('id', { count: 'exact', head: true }).eq('source', 'asnet').is('equipment', null)
    if (waiting.count && SOURCE !== 'uss') console.log(`${waiting.count} ASNET car(s) wait for their equipment (node asnet.js --from-db --write saves it): not read`)
  }
  if (FEATURES) return (await withPaid(supabase, 'one_price_lots', await upTo(build, Infinity))).filter((o) => !(Array.isArray(o.features) && o.features.some((f) => f && f.evidence && f.evidence !== 'text match'))).slice(0, limit)
  return upTo(build, limit)
}

/** a One price row in the shape the sheet read expects. An ASNET car carries its trim in the name and is matched strictly (exact_only). */
function asLot(o, ref) {
  const strict = o.source === 'asnet'
  return {
    group_key: ref.duty.onePriceGroupKey(o),
    id: o.id, source: o.source || 'uss', brand: o.brand, model: strict ? ref.duty.trimmedName(o.model, o.grade) : o.model, exact_only: strict, maker_code: o.maker_code, car_code: o.car_code, model_code: o.model_code, grade: o.auction_grade, interior_grade: null,
    mfg_year: o.mfg_year, mfg_month: o.mfg_month, mileage_km: o.mileage_km, engine_cc: o.engine_cc, transmission: o.transmission, drive: o.drive, fuel: o.fuel,
    equipment: o.equipment, notes: o.grade ? `Variant (Japanese listing): ${o.grade_ja || o.grade}` : null, inspector_report: null, sheet_url: o.sheet_url, photos: o.photos, seats: o.seats, sales_points: null,
  }
}

/** the same car was already read as a bidding car: copy that result (no Claude call). @returns {boolean} copied */
async function copyFromBid(o) {
  const { data: found } = await supabase.from('lots').select('*').eq('ex_key', o.ex_key).not('enriched_at', 'is', null).order('enriched_at', { ascending: false }).limit(1).maybeSingle()
  if (!found) return false
  const [l] = await withPaid(supabase, 'lots', [found])
  const patch = {}
  for (const k of READ_FIELDS) if (l[k] !== undefined && l[k] !== null) patch[k] = l[k]
  const { data: c } = await supabase.from('lot_costs').select('*').eq('lot_id', l.id).maybeSingle()
  const { data: d } = await supabase.from('lot_docket_decisions').select('status,reason,docket_id').eq('lot_id', l.id).maybeSingle()
  const { data: f } = await supabase.from('lot_features').select('key,label,grp,source,evidence').eq('lot_id', l.id)
  const up = await supabase.from('one_price_lots').update({
    ...patch, features: f?.length ? f : null, enriched_at: new Date().toISOString(), enrich_note: 'copied from the same car read as a bidding car',
    docket_id: c?.docket_id || d?.docket_id || null, docket_status: d?.status || null, docket_reason: d?.reason || null,
    age_months: c?.age_months ?? null, duty_myr: c?.duty_myr ?? null, duty_after_matang_myr: c?.duty_after_matang_myr ?? null, matang_from: c?.matang_from ?? null,
  }).eq('id', o.id)
  if (up.error) throw new Error(up.error.message)
  return true
}

async function enrichOnePrice(o, ref) {
  if (!FORCE && await copyFromBid(o)) { stats.copied++; return { copied: true } }
  const r = await enrichLot({ lot: asLot(o, ref), ref, ask: claude.ask, imageBlock: claude.imageBlock, zoom: headerZoom })
  const dec = r.decided?.decision
  const docketFields = {
    docket_id: r.cost?.docket_id || dec?.docket?.id || null, docket_status: dec?.status || null, docket_reason: dec?.reason ? String(dec.reason).slice(0, 400) : null,
    age_months: r.cost?.age_months ?? null, duty_myr: r.cost?.duty_myr ?? null, duty_after_matang_myr: r.cost?.duty_after_matang_myr ?? null, matang_from: r.cost?.matang_from ?? null,
  }
  const up = await supabase.from('one_price_lots').update({
    ...r.patch, enriched_at: new Date().toISOString(), enrich_note: r.notes.join('; ') || null,
    features: r.features?.length ? r.features : null,
    ...(ref.duty.isOwnChoice(o.docket_reason) ? {} : docketFields),      // a docket staff chose for this car stays
  }).eq('id', o.id)
  if (up.error) throw new Error(up.error.message)
  if (r.cost) stats.priced++
  stats.words += await saveWords(supabase, ref, r.learned)
  return r
}

// ── the run ───────────────────────────────────────────────────────────────────

async function pass(label, rows, ref, work, table) {
  console.log(`\n${rows.length} ${label} to do${DRY ? ' (dry run)' : ''}`)
  if (DRY) { rows.slice(0, 20).forEach((l) => console.log(' -', l.brand, l.model, l.lot_no || l.ex_key, l.sheet_url ? '' : '(no sheet)')); if (rows.length > 20) console.log(`   ... and ${rows.length - 20} more`); return }
  let finished = 0
  const started = Date.now()
  // handles one car and never throws. { alone: true }: no Claude reading yet, so the next car must still wait
  const one = async (lot) => {
    try {
      // an error here comes from before anything is saved (the sheet is read first), so the same car can be tried again
      const r = await patiently(() => work(lot, ref), { stopped: () => stop })
      const at = `[${++finished}/${rows.length}]`
      if (r.copied) { console.log(`${at} ${lot.brand} ${lot.model} ${lot.ex_key}: copied from the bidding record`); return { alone: true } }
      stats.done++
      if (r.patch?.needs_review) stats.flagged++
      console.log(`${at} ${lot.brand} ${lot.model} ${lot.lot_no || lot.ex_key}: ${r.cost ? 'duty RM ' + r.cost.duty_myr : 'no duty'} (${r.decided ? r.decided.decision.status : r.docketSource || 'no docket'}) [${(r.features || []).length} features]${r.patch?.needs_review ? ' ⚠ CHECK SHEET: ' + r.patch.review_note : ''}${r.notes.length ? ' · ' + r.notes[0] : ''}`)
      return {}
    } catch (e) {
      // nothing else can be read either: start nothing more (the cars stay unread and are read by the next run)
      if (cannotUse(e.message)) {
        if (!stop) console.log('STOPPED: Claude cannot be used now. ' + (/credit/i.test(e.message) ? 'The API credit is used up: add credit under Plans & Billing in the Claude Console, then run again.' : /authentication|x-api-key/i.test(e.message) ? 'The API key is rejected: put a working ANTHROPIC_API_KEY in scraper/.env, then run again.' : e.message))
        stop = true
        process.exitCode = 1
        return {}
      }
      stats.failed++
      console.log(`[${++finished}/${rows.length}] ${lot.brand} ${lot.model} ${lot.lot_no || lot.ex_key}: FAILED ${e.message}`)
      await supabase.from(table).update({ enrich_note: ('AI: ' + e.message).slice(0, 300) }).eq('id', lot.id)
      return {}
    }
  }
  await runPool(rows, one, { parallel: PARALLEL, stopped: () => stop })
  if (finished) console.log(`  ${finished} car(s) in ${((Date.now() - started) / 60000).toFixed(1)} minutes (${((Date.now() - started) / 1000 / finished).toFixed(1)} s a car, ${PARALLEL} at a time)`)
}

async function main() {
  if (!claude.isReady() && !DRY) { console.log('ANTHROPIC_API_KEY is empty in scraper/.env: nothing done.'); process.exit(1) }
  const flagCol = await supabase.from('lots').select('needs_review').limit(1)
  if (flagCol.error) { console.log('Run supabase/migrations/44_enrich_one_price_review_flag.sql first (the "check the sheet" flag column is missing): ' + flagCol.error.message); process.exit(1) }
  const ref = await loadRef()
  if (!ref.dictionary) console.log('Note: run supabase/migrations/69 and 70 (feature dictionary) in the Supabase SQL editor. Until then no new feature words are learned.')
  if (!ref.hasSheetInfo) console.log('Note: run supabase/migrations/68_sheet_names_interior.sql in the Supabase SQL editor. Until then the Japanese names and the interior colour column are not saved.')
  console.log(`Reference: ${ref.dockets.length} dockets, rates ${Object.keys(ref.fx).join(', ') || 'NONE'}`)
  if (!ref.dockets.length) { console.log('No dockets in the database. Run: node ../scripts/copy-reference.mjs'); process.exit(1) }

  let left = LIMIT
  if (ONLY !== 'oneprice') {
    const lots = await bidLots(left)
    await pass('bidding car(s)', lots, ref, enrichBid, 'lots')
    left -= lots.length
  }
  if (ONLY !== 'bid' && left > 0 && !stop) {
    const probe = await supabase.from('one_price_lots').select('enriched_at').limit(1)
    if (probe.error) console.log('\nOne price cars skipped: ' + probe.error.message + ' (run migration 44 first)')
    else await pass('One price car(s)', await onePriceRows(left), ref, enrichOnePrice, 'one_price_lots')
  }
  if (DRY) return
  // many failures and not one car read: the step failed, whatever the reason (the dashboard must not show it as done)
  if (stats.failed >= 10 && !stats.done) process.exitCode = 1
  console.log(`\nDone ${stats.done} (read by Claude), copied ${stats.copied} (same car already read), duty worked out for ${stats.priced}, flagged "check the sheet" ${stats.flagged}, failed ${stats.failed}. New words in the feature dictionary: ${stats.words}. ${claude.summary()}`)
}

main().catch((e) => { console.error(e); process.exit(1) })
