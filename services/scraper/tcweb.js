'use strict'

/**
 * TC-web (TAA / CAA and the other AA auction houses) scraper.
 * TC-web follows the USS style: AA auction cars (with a bid date and, when the list shows it, a bid time) and AA One-Priced cars.
 * Stock (the 144,000 stock cars) is NOT read: ASNET already has those.
 *
 *   node tcweb.js --maker LEXUS --model NX --year-from 2022 --take-over            DRY RUN of one model: prints the cars, saves nothing
 *   node tcweb.js ... --write                                                      the same, and saves the cars and their pictures
 *   node tcweb.js ... --type aa | one | all                                        only AA auction cars, only One-Priced, or both (default all)
 *   node tcweb.js ... --pages 1                                                    read only the first result page
 *   node tcweb.js ... --detail 3                                                   (dry run) also open the 3rd car of the page: its sheet and pictures
 *   node tcweb.js --list-models LEXUS --take-over                                  the models TC-web has for a make
 *   node tcweb.js --from-db --write --take-over                                    the saved targets (source tcweb): one model at a time, claimed in the database,
 *                                                                                  so a second PC skips a model that is claimed or done today. --again runs finished ones too.
 *
 * One ID is one browser: --take-over signs out whoever uses the TC-web ID now (also your own Chrome). Use it on one PC at a time.
 * Needs .env:  TCWEB_URL  TCWEB_NUMBER  TCWEB_ID  TCWEB_PASS  (see tcweb-probe.js), and for --write the R2 keys and migration 162.
 * A car that is saved already only has its price and time refreshed. A One-Priced car TC-web no longer lists is removed after a complete read
 * of its model (more than 5 and more than half at once is held back: --remove-many).
 */

require('dotenv').config()
const { chromium } = require('playwright')
const site = require('./lib/tcweb/site')
const { rowToCar } = require('./lib/tcweb/map')
const { saveCar, removeGone } = require('./lib/tcweb/save')
const { runModel, isNetwork, stopText } = require('./lib/modelrun')

const has = (f) => process.argv.includes(f)
const arg = (f) => { const i = process.argv.indexOf(f); return i > -1 ? process.argv[i + 1] : null }
const WRITE = has('--write')
const REDO_PICS = has('--redo-pictures')      // fetch the pictures of cars already saved again (the bigger files), not only of new cars
const KINDS = { aa: ['bid'], one: ['one_price'], all: ['bid', 'one_price'] }
const TYPE = arg('--type') || 'all'
const MAX_CARS = Number(arg('--max-cars')) || 0

function line(c, result) {
  const price = c.price_jpy != null ? `¥${c.price_jpy}` : '-'
  const when = `${c.auction_date}${c.bid_time ? ' ' + c.bid_time : ''}`
  const mark = result ? { saved: '✓', updated: '↻', taken: '=', failed: '✗', would: ' ' }[result.status] : ' '
  return `  ${mark} ${c.kind === 'one_price' ? 'ONE-PRICE' : c.kind.toUpperCase().padEnd(9)} | ${c.venue} #${c.lot_no} | ${when} | ${c.model} ${c.grade || ''} | ${c.model_code || '-'} | ${c.mfg_year || '?'}/${c.mfg_month || '?'} | ${c.mileage_km ?? '?'} km | score ${c.auction_grade || '-'} ${c.interior_grade || ''} | ${price}`
}

// ── pictures ──────────────────────────────────────────────────────────────────

let r2, storage

/**
 * Opens the car, takes its pictures and the auction sheet (fetched by the car window itself: a request from outside gets 403) and puts them in R2.
 * AA auction cars go under "l/" (R2 deletes those after a few days, as for USS); One-Priced cars under "a/" (kept; deleted with the car).
 */
let sizeSaid = false
async function fetchPhotos(page, car) {
  const keys = []
  try {
    const d = await site.readDetail(page, car.popup, { download: true, first: car.thumb ? [car.thumb] : [] })
    const keyFor = (name) => (car.kind === 'one_price' ? storage.keyFor(car.ex_key, name) : r2.buildR2Key(car.ex_key, name))
    const photos = []
    for (let i = 0; i < d.photoData.length; i++) {
      const { key, url } = await r2.uploadImage(keyFor('p' + String(i + 1).padStart(2, '0')), d.photoData[i].data); keys.push(key); photos.push(url)
    }
    let sheet = null
    if (d.sheetData) { const { key, url } = await r2.uploadImage(keyFor('sheet'), d.sheetData); keys.push(key); sheet = url }
    if (!sizeSaid) { sizeSaid = true; console.log(`      [pictures: file size used = ${d.sizeUsed}]`) }
    return { photos, sheet, seats: d.seats, keys, error: null }
  } catch (e) { if (keys.length) await r2.deleteObjects(keys); return { photos: [], sheet: null, keys: [], error: e.message } }
}

// ── one model ─────────────────────────────────────────────────────────────────

/**
 * Searches one model and reads every result page. In write mode each page's cars are saved while that page is open.
 * @returns {Promise<boolean>} true = every page was read and nothing failed (the model may be marked done)
 */
async function scrapeModel(page, t, counters, db) {
  await site.openSearch(page)
  await site.setupFilters(page, { yearFrom: t.year_from, yearTo: t.year_to, scoreFrom: t.score_from })
  const make = await site.chooseMake(page, { code: t.maker_code, name: t.maker })
  const model = await site.chooseModel(page, { code: t.car_code, name: t.model })
  console.log(`SEARCH ${make.name} / ${model.name}  (all AA sites, One-Priced on, Stock off${t.year_from ? ', year from ' + t.year_from : ''})`)
  const target = { brand: t.brand || make.name, model: t.saved_model || model.name, maker_code: make.code, car_code: model.code }
  // the model list shows how many cars the model has under the filters just set: 0 = nothing to search, so the search (and its "No search result" page) is skipped
  const none = model.count === 0
  const pages = none ? 0 : await site.search(page)
  if (!pages) {
    console.log(none ? '  0 cars listed for this model: search skipped' : '  nothing found')
    // an empty list is a complete read: One-Priced cars saved earlier for this model are gone from TC-web (the usual safety stop applies)
    if (WRITE && KINDS[TYPE].includes('one_price') && !MAX_CARS && !arg('--pages')) {
      const g = await removeGone({ db, target, seen: new Set(), write: true, yearFrom: t.year_from, allowMany: has('--remove-many') })
      if (g.error) { counters.failed++; console.log('  removal check failed: ' + g.error); return false }
      if (g.blocked) { counters.removal_blocked = (counters.removal_blocked || 0) + 1; console.log(`  ${g.gone.length} of ${g.saved} saved One-Priced cars are not listed any more: NOT removed (--remove-many removes them)`) }
      else if (g.removed) { counters.removed = (counters.removed || 0) + g.removed; console.log(`  removed ${g.removed} One-Priced car(s) TC-web no longer lists`) }
    }
    return true
  }
  const failedBefore = counters.failed
  const seenOne = new Set()
  let kept = 0
  const rows = await site.readAll(page, pages, {
    maxPages: Number(arg('--pages')) || 0,
    onPage: async (cars, p) => {
      console.log(`[page ${p}/${pages}] ${cars.length} rows`)
      for (const r of cars) {
        const c = rowToCar(r, target)
        counters[c.kind] = (counters[c.kind] || 0) + 1
        if (c.kind === 'one_price') seenOne.add(c.ex_key)
        if (!KINDS[TYPE].includes(c.kind)) continue
        if (MAX_CARS && kept >= MAX_CARS) continue
        kept++
        const res = await saveCar({ db, car: c, write: WRITE, fetchPhotos: () => fetchPhotos(page, c), force: REDO_PICS })
        if (res.status === 'failed') { counters.failed++; if (isNetwork(res.message)) t.network = true }      // lib/modelrun.js: a network trouble is waited out, not counted toward the stop
        else counters[res.status] = (counters[res.status] || 0) + 1
        console.log(line(c, res) + (res.message ? `\n      ${res.message}` : ''))
      }
    },
  })
  const complete = !arg('--pages') && !MAX_CARS && rows.length > 0
  // a One-Priced car that a complete read no longer finds is gone from TC-web
  if (WRITE && complete && KINDS[TYPE].includes('one_price')) {
    const g = await removeGone({ db, target, seen: seenOne, write: true, yearFrom: t.year_from, allowMany: has('--remove-many') })
    if (g.error) { counters.failed++; console.log('  removal check failed: ' + g.error) }
    else if (g.blocked) { counters.removal_blocked = (counters.removal_blocked || 0) + 1; console.log(`  ${g.gone.length} of ${g.saved} saved One-Priced cars are not listed any more: NOT removed (looks like a broken search). --remove-many removes them.`) }
    else if (g.removed) { counters.removed = (counters.removed || 0) + g.removed; console.log(`  removed ${g.removed} One-Priced car(s) TC-web no longer lists`) }
  }
  return complete && counters.failed === failedBefore
}

// ── runs ──────────────────────────────────────────────────────────────────────

const toTarget = (r) => ({
  id: r.id, label: r.label, maker_code: r.maker_code, car_code: r.car_code, brand: r.brand_name, saved_model: r.model_name,      // the names the cars are saved under (ours); TC-web's are found by the codes
  year_from: r.year_from || null, year_to: r.year_to || null, score_from: scoreFrom(r),
})
/** the lowest numeric score of the target's scores (4.5 -> 45, the value of TC-web's Score box); null when it has none */
function scoreFrom(r) {
  const nums = (r.scores || []).map(Number).filter((n) => Number.isFinite(n) && n > 0)
  return nums.length ? Math.round(Math.min(...nums) * 10) : null
}

const clock = () => new Date().toLocaleTimeString('en-GB')
/** "12 of 474 models done in this round": shown on every model line, so a window left open shows how far the run is */
async function progress(db) {
  try {
    const since = process.env.SKIP_DONE_SINCE || new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate()).toISOString()
    const all = await db.from('scrape_targets').select('id', { count: 'exact', head: true }).eq('source', 'tcweb').eq('enabled', true)
    const done = await db.from('scrape_targets').select('id', { count: 'exact', head: true }).eq('source', 'tcweb').eq('enabled', true).gte('completed_at', since)
    if (all.error || done.error) return 'progress unknown'
    return `${done.count} of ${all.count} models done in this round`
  } catch { return 'progress unknown' }
}

async function claimedRun(page, counters, db) {
  const { claimTarget, releaseTarget, completeTarget, touchTarget, INSTANCE_ID } = require('./lib/lock')
  let failedInRow = 0, current = null, lastWhy = 'failed'
  const stop = async () => { try { if (current) await releaseTarget(current) } catch {} ; setTimeout(() => process.exit(130), 200) }
  process.once('SIGINT', stop); process.once('SIGTERM', stop)
  if (has('--again')) process.env.SKIP_DONE_SINCE = '9999-12-31T00:00:00Z'
  const tried = new Set()
  console.log(`This run is "${INSTANCE_ID}": it claims one model at a time; a model claimed or finished by another PC is skipped`)
  for (;;) {
    const row = await claimTarget('bid', null, tried, null, 'tcweb')
    if (!row) break
    tried.add(row.id); current = row.id
    console.log(`\n[${clock()}] [claimed by ${INSTANCE_ID}] ${row.label}   — ${await progress(db)}`)
    const tgt = toTarget(row)
    const res = await runModel({ run: () => scrapeModel(page, tgt, counters, db), target: tgt, counters })
    const done = res.done
    if (done) failedInRow = 0; else { failedInRow++; lastWhy = res.why }
    if (done && !MAX_CARS && await touchTarget(row.id)) await completeTarget(row.id, null)
    else await releaseTarget(row.id)
    if (failedInRow >= 3) { console.log('\n' + stopText(lastWhy, 'TC-web').replace('(is this account open on another PC?)', '(was the ID used on another PC?)')); break }
  }
  console.log(`\n[${clock()}] FINISHED: ${tried.size} model(s) claimed by this PC. ${await progress(db)}`)
}

async function main() {
  if (!KINDS[TYPE]) throw new Error('--type must be aa, one or all')
  const one = arg('--maker') && arg('--model')
  if (!has('--list-models') && !has('--from-db') && !one) throw new Error('Say what to read: --maker <name> --model <name>, or --from-db, or --list-models <maker>')
  if (has('--from-db') && !WRITE) throw new Error('--from-db needs --write (the claim marks models done). To look at one model use --maker and --model')
  let db = null
  if (WRITE) {
    db = require('./lib/db')
    const probe = await db.from('scrape_targets').select('id').eq('source', 'tcweb').limit(1)
    if (probe.error) throw new Error('Run supabase/migrations/162_tcweb_source.sql in the Supabase SQL Editor first: ' + probe.error.message)
    r2 = require('./lib/r2'); storage = require('./lib/asnet/storage')
    const sharp = require('sharp')
    await storage.assertServed({ upload: r2.uploadImage, remove: r2.deleteObjects, picture: await sharp({ create: { width: 1, height: 1, channels: 3, background: '#fff' } }).jpeg().toBuffer() })
  }
  console.log(WRITE ? 'WRITE mode: cars and pictures will be saved' : 'DRY RUN: nothing is saved (add --write to save)')
  const browser = await chromium.launch({ headless: false, slowMo: 60 })
  const page = await browser.newPage()
  page.setDefaultTimeout(60000); page.setDefaultNavigationTimeout(60000)
  const counters = { bid: 0, one_price: 0, sold: 0, other: 0, saved: 0, updated: 0, taken: 0, would: 0, failed: 0 }
  try {
    await site.login(page, { takeOver: has('--take-over') })
    if (has('--list-models')) {
      await site.openSearch(page)
      const make = await site.chooseMake(page, { name: arg('--list-models') })
      const models = await site.listModels(page)
      console.log(`${make.name}: ${models.length} models`)
      for (const m of models) console.log(`  ${m.code}  ${m.label}`)
      return
    }
    if (has('--from-db')) await claimedRun(page, counters, db)
    else {
      const t = { maker: arg('--maker'), model: arg('--model'), year_from: arg('--year-from'), year_to: arg('--year-to'), score_from: arg('--score-from') }
      try { await scrapeModel(page, t, counters, db) } catch (e) { counters.failed++; console.log('  failed: ' + e.message) }
      if (arg('--detail') && !WRITE) {
        const d = await site.readDetail(page, Number(arg('--detail')), { download: true })
        const dir = require('path').join(__dirname, 'out', 'tcweb', 'pics'); require('fs').mkdirSync(dir, { recursive: true })
        const sharp = require('sharp')
        console.log(`picture file size used: ${d.sizeUsed}; ${d.photoData.length} picture(s), sheet ${d.sheetData ? 'yes' : 'no'}`)
        for (const [i, f] of d.photoData.entries()) { require('fs').writeFileSync(require('path').join(dir, `p${i + 1}.jpg`), f.data); const m = await sharp(f.data).metadata().catch(() => ({})); console.log(`  ${f.path}  ${m.width}x${m.height}  ${f.data.length} bytes`) }
        if (d.sheetData) { const m = await sharp(d.sheetData).metadata(); console.log(`  sheet ${m.width}x${m.height}  ${d.sheetData.length} bytes`) }
        delete d.photoData; delete d.sheetData
        console.log(`\ncar ${arg('--detail')} detail: sheet ${d.sheet ? 'yes' : 'NO'}, ${d.photos.length} picture(s), seats ${d.seats ?? '-'}, recycle ${d.recycle ?? '-'}`)
        console.log(JSON.stringify(d))
      }
    }
  } finally { setTimeout(() => process.exit(0), 200); await browser.close().catch(() => {}) }
  console.log('\n' + JSON.stringify(counters))
}
main().catch((e) => { console.error(e.message); process.exit(1) })
