// ASNET list row -> One price car, matching of names, saving, removing sold cars, reading every page.   node tests/asnet-map.test.mjs
import { createRequire } from 'node:module'
const require = createRequire(import.meta.url)
// writer.js opens a database client when loaded: give it harmless values (nothing is called)
process.env.SUPABASE_URL ||= 'http://localhost:1'; process.env.SUPABASE_SERVICE_KEY ||= 'x'
const { exKey, slotOwner, venueName, isAsOne, bareModel, wantedModel, stripCount, matchModels, onAsnet, ourMake, savedModel, rowToCar, nameKey } = require('../services/scraper/lib/asnet/map.js')
const { saveCar, removeGone, isOtherCar } = require('../services/scraper/lib/asnet/save.js')
const { readAllPages } = require('../services/scraper/lib/asnet/read.js')
const { eraToYear, normalizeFormCode } = require('../services/scraper/lib/asnet/extract.js')

let fails = 0
const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++ }

// a row as the real list gave it (an AS-One Price Alphard: no auction date)
const row = { lot_no: 'F551250167', auction_method: 'AS-One Price', auction_date: null, location: '千葉県', make: 'TOYOTA', car_name: 'ALPHARD', grade: 'Z', model_code_raw: 'AGH40W', engine_cc: 2500, mfg_year_western: 2026, mileage: 3000, color: 'Pearl', gear: 'FAT', score_grade: '4.5', wholesale_price: 5080000 }
const car = rowToCar(row)
ok(car && car.deadline === null && car.source === 'asnet', 'a car without an auction date is usable, with no deadline')
ok(car.price_jpy === 5080000 && car.brand === 'TOYOTA' && car.model === 'ALPHARD' && car.grade === 'Z' && car.auction_grade === '4.5', 'price, make, model, variant and score each in their own field')
ok(car.model_code === 'AGH40W' && car.mfg_year === 2026 && car.mileage_km === 3000 && car.engine_cc === 2500 && car.transmission === 'AT' && car.venue === 'Chiba', 'the figures carry over, the place in English')
ok(venueName('大阪府') === 'Osaka' && venueName('北海道') === 'Hokkaido' && venueName('どこか') === 'Japan' && venueName('') === 'Japan', 'prefectures, and a fallback')
ok(/^[0-9a-f]{32}$/.test(car.ex_key) && car.ex_key === exKey('f551250167') && car.ex_key !== exKey('F551250168'), 'the key is a code that names nothing, from the lot number')
ok(rowToCar({ ...row, lot_no: '' }) === null && rowToCar({ ...row, make: '' }) === null && rowToCar({ ...row, car_name: '' }) === null, 'a row without lot number, make or name is not usable')
ok(rowToCar({ ...row, grade: 'Z JBL sound &amp; rear monitor' }).grade === 'Z JBL SOUND & REAR MONITOR', 'text encoded twice is decoded')
ok(rowToCar({ ...row, model_code_raw: '-1' }).model_code === null, 'the "-1" code means none')
ok(isAsOne('AS-One Price') && isAsOne('AS-One Price (5stars)') && !isAsOne('AA-One Price') && !isAsOne('AA-Bid') && !isAsOne(''), 'only AS-One Price is the wanted sale type')
ok(eraToYear('R7') === 2025 && eraToYear('H30') === 2018 && normalizeFormCode('3BA-AGH40W') === 'AGH40W' && nameKey('Land-Cruiser') === 'LANDCRUISER', 'helpers')

// ── names ──
const mini = new Set(['CLUBMAN', 'CROSSOVER'])
ok(wantedModel(mini, 'MINI', 'MINI CLUBMAN') && !wantedModel(mini, 'MINI', 'MINI PACEMAN') && !wantedModel(undefined, 'MINI', 'MINI'), 'names with the make in front match ours')
ok(bareModel('MAZDA', 'MAZDA3 SEDAN') === 'MAZDA3 SEDAN' && savedModel('MINI', 'MINI CLUBMAN') === 'CLUBMAN' && savedModel('MINI', 'MINI') === 'MINI', 'only a whole make word in front is dropped')
ok(savedModel('SUBARU', 'IMPREZA SPORTS') === 'IMPREZA SPORT' && savedModel('ALFA ROMEO', 'JULIA') === 'GIULIA' && savedModel('DODGE', 'DODGE CHARENGER') === 'CHALLENGER' && savedModel('CADILLAC', 'CADILLAC CT5') === 'CT5' && savedModel('VOLKSWAGEN', 'GOLF') === 'GOLF', 'saved cars are named like the other source; a broader name stays')
ok(stripCount('CT5 (7)') === 'CT5' && stripCount('COPEN(TOYOTA)') === 'COPEN(TOYOTA)', 'only a trailing number in brackets is dropped')
const list = (names) => names.map((name, i) => ({ code: String(i), name }))
let mm = matchModels('MINI', ['3HB', '5HB', 'CLUBMAN', 'COUNTRYMAN', 'CROSSOVER', 'ACEMAN'], list(['MINI', 'MINI CLUBMAN', 'MINI CROSSOVER', 'MINI COUPE']))
ok(mm.keep.map((c) => c.name).join() === 'MINI,MINI CLUBMAN,MINI CROSSOVER' && mm.missing.join() === 'ACEMAN', 'listed matches work, each ASNET model once, the rest is reported')
mm = matchModels('VOLKSWAGEN', ['GOLF GTI', 'GOLF R VARIANT'], list(['GOLF', 'GOLF VARIANT', 'GOLF GTE']))
ok(mm.keep.map((c) => c.name).join() === 'GOLF,GOLF VARIANT' && !mm.missing.length, 'a variant is found under the broader name')
ok(onAsnet('ABARTH', '595C').brand === 'FIAT' && onAsnet('MERCEDES MAYBACH', 'S-CLASS').brand === 'MAYBACH' && ourMake('Fiat', 'Abarth') === 'ABARTH' && ourMake('Fiat', '500') === 'FIAT' && ourMake('Maybach', 'S-CLASS') === 'MERCEDES MAYBACH', 'Abarth sits under Fiat, Mercedes Maybach is Maybach')
const abarth = rowToCar({ ...row, make: 'Fiat', car_name: 'Abarth', grade: '595 Turismo' })
ok(abarth.brand === 'ABARTH' && abarth.model === '595 TURISMO', 'an Abarth is saved under our make')

// ── saving, with a pretend database and pretend photos ──
const full = { ...car, maker_code: '1010', car_code: '10102070' }
function fakeDb({ slot = null, rows = [], slotError = null, insertError = null, updated = [{ id: 1 }] } = {}) {
  const log = { inserts: [], updates: [], deletes: [], upserts: 0, filters: [] }
  const q = (result, kind) => {
    const c = { select: () => c, eq: (k, v) => { log.filters.push(`${kind} ${k}=${v}`); return c }, in: (k, v) => { log.filters.push(`${kind} ${k} in ${v.length}`); return c }, order: () => c, range: async () => ({ data: rows, error: slotError }), maybeSingle: async () => result, then: (a, b) => Promise.resolve(result).then(a, b) }
    return c
  }
  const db = { from: () => ({
    select: () => q({ data: slot, error: slotError }, 'select'),
    insert: async (r) => { log.inserts.push(r); return { error: insertError } },
    update: (r) => { log.updates.push(r); return q({ data: updated, error: null }, 'update') },
    delete: () => { log.deletes.push(1); return q({ error: null }, 'delete') },
    upsert: async () => { log.upserts++; return { error: null } },
  }) }
  return { db, log }
}
async function run({ gone = [], photoError = null, write = true, ...dbo } = {}) {
  const { db, log } = fakeDb(dbo)
  log.fetched = []; log.removed = []; log.cleaned = []
  const res = await saveCar({ db, car: full, write, isGone: async (u) => gone.includes(u), removePhotos: async (k) => { log.removed.push(...k) },
    cleanup: async (k, keep) => { log.cleaned.push({ k, keep }); return null },
    fetchPhotos: async (keep) => { log.fetched.push(keep); return photoError ? { photos: [], sheet: null, keys: [], error: photoError } : { photos: ['new-f'], sheet: null, keys: ['k1'], error: null } } })
  return { res, log }
}
const untouched = (l) => !l.inserts.length && !l.updates.length && !l.deletes.length && !l.upserts && !l.fetched.length && !l.removed.length
const ours = { id: 1, ex_key: full.ex_key, source: 'asnet', photos: ['old-f'], sheet_url: 'old-sheet', brand: 'TOYOTA', model_code: '3BA-AGH40W', mfg_year: 2025 }
let t = await run({ slot: { id: 9, ex_key: full.ex_key, source: 'uss', photos: ['u'] } })
ok(t.res.status === 'taken' && untouched(t.log), 'a row of the other source is never touched')
t = await run({ slotError: { message: 'down' } })
ok(t.res.status === 'failed' && untouched(t.log), 'cannot read what is saved: nothing is written')
t = await run({ write: false })
ok(t.res.status === 'would' && untouched(t.log), 'dry run writes and downloads nothing')
t = await run()
ok(t.res.status === 'saved' && t.log.inserts.length === 1 && t.log.inserts[0].photos[0] === 'new-f' && !t.log.upserts, 'a new car is inserted, never upserted')
t = await run({ slot: ours })
const patch = t.log.updates[0]
ok(t.res.status === 'updated' && !t.log.fetched.length && patch.price_jpy === 5080000 && patch.last_seen_at, 'a saved car gets its price and last-seen time')
ok(!['mfg_year', 'mileage_km', 'model_code', 'color', 'transmission', 'photos'].some((k) => k in patch), 'what the sheet reading filled in is left alone, and working photos are kept')
ok(t.log.filters.includes('update source=asnet'), 'the update is limited to ASNET rows')
t = await run({ slot: ours, gone: ['old-f'] })
ok(t.res.repaired === true && t.log.updates[0].photos[0] === 'new-f' && !('sheet_url' in t.log.updates[0]), 'a missing cover is fetched again; the saved sheet link is not wiped')
t = await run({ slot: ours, gone: ['old-sheet'] })
ok(t.res.repaired === true, 'a missing sheet is fetched again')
t = await run({ slot: ours, gone: ['old-f'], photoError: 'HTTP 500' })
ok(t.res.status === 'failed' && t.log.fetched[0] === true && !t.log.removed.length && !t.log.deletes.length && !('photos' in t.log.updates[0]), 'a failed repair deletes nothing and keeps the photo links')
t = await run({ photoError: 'HTTP 500' })
ok(t.res.status === 'failed' && !t.log.inserts.length, 'a new car without photos is not saved')
t = await run({ slot: { ...ours, brand: 'NISSAN' } })
ok(t.res.status === 'saved' && t.log.deletes.length === 1 && t.log.inserts.length === 1, 'the same lot number showing another car replaces it')
t = await run({ slot: { ...ours, brand: 'NISSAN' }, photoError: 'HTTP 500' })
ok(t.res.status === 'failed' && !t.log.deletes.length, 'it is not replaced when the new photos cannot be fetched')
ok(!isOtherCar(ours, car) && !isOtherCar({ ...ours, model_code: '3BA-AGH40W-PFXSK' }, car) && isOtherCar({ ...ours, model_code: 'GGH30W' }, car) && isOtherCar({ ...ours, mfg_year: 2020 }, car), 'a longer code or a year corrected by one is the same car')
t = await run({ slot: ours, updated: [] })
ok(t.res.status === 'taken', 'the row changed while reading: reported, not saved')
t = await run({ insertError: { code: '23505', message: 'dup' } })
ok(t.res.status === 'taken' && !t.log.removed.length, 'saved by another run meanwhile: its photos are not removed')
ok(slotOwner(full, null) === 'free' && slotOwner(full, ours) === 'ours' && slotOwner(full, { source: 'uss', ex_key: full.ex_key }) === 'taken', 'a row is ours only when it is this ASNET car')

// ── removing the cars no longer listed ──
const saved = Array.from({ length: 20 }, (_, i) => ({ id: i, ex_key: 'k' + i, brand: 'TOYOTA', model: 'ALPHARD' }))
const seenAll = (n) => new Set(saved.slice(0, n).map((c) => c.ex_key))
const prune = async (seen, extra = {}) => { const f = fakeDb({ rows: extra.rows || saved }); const cleaned = []; const r = await removeGone({ db: f.db, target: { maker_code: '1010', car_code: '10102070' }, seen, write: true, cleanup: async (k, keep = []) => { cleaned.push(k + ':' + keep.length); return null }, ...extra }); return { r, log: f.log, cleaned } }
let p = await prune(seenAll(17))
ok(p.r.removed === 3 && p.log.filters.includes('delete id in 3') && p.log.filters.includes('delete source=asnet'), 'cars no longer listed are removed, ASNET rows only')
ok(p.log.filters.includes('select source=asnet') && p.log.filters.includes('select maker_code=1010') && p.log.filters.includes('select car_code=10102070'), 'only that model is looked at')
p = await prune(seenAll(20))
ok(p.r.removed === 0 && !p.log.deletes.length, 'everything still listed: nothing is removed')
p = await prune(seenAll(5))
ok(p.r.blocked && !p.log.deletes.length, 'most of a model disappearing at once is held back')
p = await prune(seenAll(5), { allowMany: true })
ok(p.r.removed === 15, '--remove-many allows it')
p = await prune(new Set(), { rows: saved.slice(0, 3) })
ok(p.r.removed === 3, 'a small model that sold out is cleared')
p = await prune(seenAll(17), { write: false })
ok(p.r.gone.length === 3 && !p.log.deletes.length, 'dry run only counts')

// ── reading every page ──
const pages = (n, size = 2) => Array.from({ length: n }, (_, p) => Array.from({ length: size }, (_, i) => ({ lot_no: `L${p}-${i}` })))
async function read(data, { units = data.flat().length, maxPages = 50, stuck = false, unitsAt = null } = {}) {
  let at = 0
  const page = { evaluate: async () => { const u = unitsAt ? unitsAt(at) : units; return u == null ? 'Searched for TOYOTA' : `${u.toLocaleString('en-US')} units found / Model year` }, waitForTimeout: async () => {} }
  const site = { extractRows: async () => data[at], getPagingInfo: async () => ({ current: at + 1, total: data.length }), goToNextPage: async () => { if (!stuck) at++; return true } }
  return readAllPages({ page, site, maxPages })
}
let r = await read(pages(3))
ok(r.complete && r.rows.length === 6, 'all pages read and the count matches: complete')
r = await read(pages(9, 100), { units: 900 })
ok(r.complete && r.rows.length === 900, 'nine pages of a hundred')
ok(!(await read(pages(3), { maxPages: 1 })).complete, 'a page limit is not complete')
r = await read(pages(3), { stuck: true })
ok(!r.complete && r.rows.length === 2 && /page 2 did not load/.test(r.why), 'a next page that never loads is not complete (no page is read twice)')
ok(!(await read(pages(3), { units: 7 })).complete, 'fewer cars than the site counts is not complete')
ok(!(await read(pages(3), { units: null })).complete, 'no count on the page is not complete')
ok(!(await read(pages(3), { unitsAt: (i) => 6 - i })).complete, 'the list changing while it is read is not complete')

// ── the result page: nothing is read or pressed before it is complete, and a press waits for the new page ──
const { goToNextPage, waitForList } = require('../services/scraper/lib/asnet/page.js')
/** a pretend page that arrives step by step: each step says what the browser would see */
function slowPage({ steps, links = [] }) {
  const log = { order: [], polls: 0 }
  let at = 0
  const see = () => { const s = steps[Math.min(at, steps.length - 1)]; globalThis.document = { readyState: s.ready, title: s.title || '', body: { innerText: s.text || '' }, querySelector: (q) => (q === 'li.next a[data-page]' ? links[0] || null : q.startsWith('tr:has') && s.rows ? {} : null), querySelectorAll: () => links } }
  const page = {
    waitForFunction: async (fn) => { for (let i = 0; i < 50; i++) { see(); const v = fn(); log.polls++; if (v) { log.order.push('ready:' + v + (steps[Math.min(at, steps.length - 1)].ready)); return { jsonValue: async () => v } } at++ } throw new Error('never ready') },
    waitForNavigation: async () => { log.order.push('waiting for the new page') },
    evaluate: async (fn) => { see(); return fn() }, textContent: async () => 'list', waitForTimeout: async () => {}, reload: async () => { log.order.push('reload') },
  }
  return { page, log }
}
let w = slowPage({ steps: [{ ready: 'loading', rows: 16 }, { ready: 'loading', rows: 33 }, { ready: 'complete', rows: 50 }] })
await waitForList(w.page)
ok(w.log.polls === 3 && w.log.order.join() === 'ready:listcomplete', 'rows on a page that is still arriving are not enough: it waits until the page is complete')
w = slowPage({ steps: [{ ready: 'complete', title: 'タイムアウトしました - ASNET', text: 'The search timed out.' }] })
let thrown = null
const quietLog = console.log; console.log = () => {}
try { await waitForList(w.page) } catch (e) { thrown = e } finally { console.log = quietLog }
ok(thrown?.isSearchTimeout && !w.log.order.includes('reload'), 'the "search timed out" page is noticed at once, without reloading it')
const link = (visible, clicked, i, log) => ({ getClientRects: () => (visible ? [1] : []), scrollIntoView: () => {}, click: () => { clicked.push(i); log?.() } })
const clicked = []
const links = []
w = slowPage({ steps: [{ ready: 'complete', rows: 50 }], links })
links.push(link(false, clicked, 0), link(true, clicked, 1, () => w.log.order.push('click')))
let went = await goToNextPage(w.page)
ok(went && clicked.join() === '1' && w.log.order.join() === 'waiting for the new page,click,ready:listcomplete', 'the visible Next link is clicked, after starting to wait for the new page')
w = slowPage({ steps: [{ ready: 'complete', rows: 50 }] })
went = await goToNextPage(w.page)
ok(!went && !w.log.order.length, 'no Next link: there is no next page')

// ── sale type: the search may only run with both auction boxes off ──
const { applyFilters } = require('../services/scraper/lib/asnet/filters.js')
async function search(boxes) {
  const log = { searched: false }
  const doc = { getElementById: (id) => boxes[id] || null, querySelector: (s) => { const id = s.match(/for="(\w+)"/)?.[1]; const b = boxes[id]; return b ? { click: () => { if (!b.stuck) b.checked = !b.checked } } : null } }
  const page = { waitForSelector: async () => {}, selectOption: async () => {}, waitForFunction: async () => {}, waitForTimeout: async () => {},
    evaluate: async (fn, arg) => { globalThis.document = doc; return fn(arg) }, click: async () => { log.searched = true; throw new Error('stop here') } }
  const quiet = console.log; console.log = () => {}
  try { await applyFilters(page, { label: 't', maker_code: '1' }) } catch (e) { log.error = e.message } finally { console.log = quiet }
  return log
}
let b = { checkboxUseAA: { checked: true }, checkboxUseAAOneprice: { checked: true } }
let s = await search(b)
ok(s.searched && !b.checkboxUseAA.checked && !b.checkboxUseAAOneprice.checked, 'AA-Bid and AA-One Price are unticked before the search')
s = await search({ checkboxUseAA: { checked: true, stuck: true }, checkboxUseAAOneprice: { checked: true } })
ok(!s.searched && /AA-Bid is still ticked/.test(s.error), 'a box that stays ticked stops the search')
s = await search({ checkboxUseAA: { checked: false } })
ok(!s.searched && /AA-One Price box not found/.test(s.error), 'a missing box stops the search')

// ── photos: the same car number with another ending ──
const { findPhotos, withoutRepeats } = require('../services/scraper/lib/asnet/photos.js')
const server = (have) => { const asked = []; return { asked, get: async (e) => { asked.push(e); return have.includes(e) ? Buffer.from(e) : null } } }
let srv = server(['o', 'f', 'r', 'z', 'x', 'm', 's16', 's17', 's23', 's41', 's43'])
let got = (await findPhotos(srv.get)).map((x) => x.ending)
ok(got.join() === 'f,r,z,x,m,s16,s17,s23,s41,s43', 'letters then numbers, with gaps, past 40; the sheet is not a photo')
ok(new Set(srv.asked).size === srv.asked.length && !srv.asked.includes('o'), 'no ending is asked for twice')
srv = server(['f', 'sp1', 'sp2', 'sp21'])
got = (await findPhotos(srv.get)).map((x) => x.ending)
ok(got.join() === 'f,sp1,sp2,sp21' && !srv.asked.includes('s21') && !srv.asked.includes('sp61'), 'the sp names are found; a series stops after 20 empty numbers')
let broke = null
try { await findPhotos(async (e) => { if (e === 's5') throw new Error('HTTP 500'); return null }) } catch (e) { broke = e.message }
ok(broke === 'HTTP 500', 'a picture that cannot be checked fails the car instead of being skipped')
const shots = [{ ending: 'f', data: Buffer.from([10, 10, 10]) }, { ending: 'r', data: Buffer.from([90, 90, 90]) }, { ending: 'z', data: Buffer.from([11, 12, 11]) }]
ok((await withoutRepeats(shots, async (b) => b)).map((x) => x.ending).join() === 'f,r', 'the same shot listed twice is kept once')
const again = await run({ slot: { ...ours, photos: ['f', 'r', 'i', 'r'] } })
ok(again.res.repaired === true && again.log.fetched[0] === true && again.log.updates[0].photos[0] === 'new-f', 'a saved car with one picture twice gets its pictures again, keeping the old ones if that fails')

// ── an ASNET car's name is its model and whole trim; its docket needs the whole name and the chassis code ──
const { trimmedName, exactDocket } = await import('../packages/core/src/variant.ts')
const names = [
  [['ALPHARD', 'Z'], 'ALPHARD Z'], [['ALPHARD', 'Z MOONROOF'], 'ALPHARD Z MOONROOF'], [['ALPHARD', 'S ■SR ■JBL'], 'ALPHARD S ■SR ■JBL'],
  [['ALPHARD', null], 'ALPHARD'], [['ALPHARD', 'ALPHARD Z'], 'ALPHARD Z'], [['RX', 'RX350 F SPORT'], 'RX350 F SPORT'], [['CIVIC TYPE R', 'CIVIC TYPE R'], 'CIVIC TYPE R'],
]
for (const [[m, g], want] of names) ok(trimmedName(m, g) === want, `name of ${m} + ${g} = ${want}`)
const dk = (model, id) => ({ id, brand: 'TOYOTA', model, cc: 2493, currency_code: 'JPY', year: 2026 })
const dockets = [dk('ALPHARD Z (3BA-AGH40W)/(3BA-AGH45W)', 'z'), dk('ALPHARD G SIDE LIFT UP TILT SEAT (3BA-AGH40W)', 'g'), dk('ALPHARD S C PACKAGE (3BA-AGH40W)', 'sc')]
const pick = (name, extra = {}) => exactDocket(dockets, { brand: 'TOYOTA', model: name, model_code: '3BA-AGH40W', engine_cc: 2500, transmission: 'AT', ...extra })
ok(pick('ALPHARD Z').docket?.id === 'z' && pick('ALPHARD Z', { model_code: 'AGH40W' }).docket?.id === 'z', 'the whole name and the chassis code match: picked')
for (const n of ['ALPHARD Z MOONROOF', 'ALPHARD Z SUNROOF', 'ALPHARD G', 'ALPHARD', 'ALPHARD Z■SR', 'ALPHARD Zプレミア', 'ALPHARD EXECUTIVE LOUNGE']) {
  const r = pick(n)
  ok(!r.docket && r.candidates.length === 3, `"${n}" is not guessed: a person picks`)
}
ok(pick('ALPHARD S_C PACKAGE').docket?.id === 'sc', 'only spacing differs (S_C PACKAGE / S C PACKAGE): the same name')
ok(!pick('ALPHARD Z', { model_code: '3BA-GGH30W' }).docket, 'the same name with another chassis code: not picked')
ok(!exactDocket([...dockets, dk('ALPHARD Z (3BA-AGH40W)', 'z2')], { brand: 'TOYOTA', model: 'ALPHARD Z', model_code: '3BA-AGH40W', engine_cc: 2500 }).docket, 'two dockets with the same name: a person picks')
const { decideLot } = require('../services/scraper/lib/lotdecision.js')
const core = await import('../packages/core/src/index.ts')
let asked = 0
const decide = (model) => decideLot({ lot: { brand: 'TOYOTA', model, engine_cc: 2500, transmission: 'AT', exact_only: true }, code: '3BA-AGH40W', ref: { duty: core, dockets }, ask: async () => { asked++; return { data: {} } } })
const hit = await decide('ALPHARD Z'), miss = await decide('ALPHARD Z MOONROOF')
ok(hit.decision.status === 'trusted' && hit.decision.docket.id === 'z' && miss.decision.status === 'review' && !miss.decision.docket && !asked, 'an ASNET car: exact = used, anything else = review, and Claude is not asked to pick')

// ── ASNET pictures never expire: they are deleted with their car, and only that car's ──
const S = require('../services/scraper/lib/asnet/storage.js')
const A = 'a'.repeat(32), B = 'b'.repeat(32)
const bucket = (keys) => { const b = { keys: [...keys], listed: [], list: async (p) => { b.listed.push(p); return b.keys.filter((k) => k.startsWith(p)) }, remove: async (gone) => { b.keys = b.keys.filter((k) => !gone.includes(k)) } }; return b }
const start = () => bucket([`a/${A}/f.jpg`, `a/${A}/sheet.jpg`, `a/${A}/s16.jpg`, `l/${A}/f.jpg`, `a/${B}/f.jpg`, `l/${B}/sheet.jpg`])
let box = start()
await S.removeCarFiles(box, A)
ok(box.keys.join() === `a/${B}/f.jpg,l/${B}/sheet.jpg`, 'a removed car loses its pictures in both folders; another car keeps all of its own')
box = start()
await S.removeCarFiles(box, A, [`https://x.dev/a/${A}/f.jpg`, `https://x.dev/a/${A}/sheet.jpg`, null])
ok(box.keys.includes(`a/${A}/f.jpg`) && box.keys.includes(`a/${A}/sheet.jpg`) && !box.keys.includes(`a/${A}/s16.jpg`) && !box.keys.includes(`l/${A}/f.jpg`), 'after a new fetch only the pictures no longer used are deleted')
let refused = 0
for (const k of ['', null, undefined, 'a', '4841313332373335313035', A.slice(0, 31), A + '/', '../' + A]) { box = start(); try { await S.removeCarFiles(box, k) } catch { if (!box.listed.length && box.keys.length === 6) refused++ } }
ok(refused === 8, 'anything that is not an ASNET car key is refused before the storage is even looked at')
ok(S.keyFor(A, 'sheet') === `a/${A}/sheet.jpg` && S.onOldFolder(`https://x.dev/l/${A}/f.jpg`) && !S.onOldFolder(`https://x.dev/a/${A}/f.jpg`), 'new pictures go to the folder without expiry')
const os = require('node:os'), fsm = require('node:fs'), pathm = require('node:path')
const leftFile = pathm.join(fsm.mkdtempSync(pathm.join(os.tmpdir(), 'asnet-')), 'left.json')
const down = { list: async () => { throw new Error('network') }, remove: async () => {} }
const problem = await S.cleaner({ ops: down, file: leftFile, log: () => {} })(A)
ok(problem === 'network' && JSON.parse(fsm.readFileSync(leftFile, 'utf8')).join() === A, 'a deletion that fails is written down')
const dbWith = (row, error = null) => ({ from: () => { const c = { select: () => c, eq: () => c, maybeSingle: async () => ({ data: row, error }) }; return c } })
box = start()
let again2 = await S.retryLeftovers({ db: dbWith(null, { message: 'down' }), ops: box, file: leftFile, log: () => {} })
ok(again2.left === 1 && box.keys.length === 6, 'not knowing whether the car is saved: nothing is deleted, tried later')
again2 = await S.retryLeftovers({ db: dbWith({ photos: [`https://x.dev/a/${A}/f.jpg`], sheet_url: null }), ops: box, file: leftFile, log: () => {} })
ok(again2.left === 0 && box.keys.includes(`a/${A}/f.jpg`) && !box.keys.includes(`a/${A}/s16.jpg`), 'trying again keeps what a saved car still links to')
let deleted = []
const served = (status) => S.assertServed({ upload: async (k) => ({ url: 'https://x.dev/' + k }), remove: async (k) => deleted.push(...k), picture: Buffer.from('x'), get: async () => ({ ok: status === 200, status }) }).then(() => true, (e) => e.message)
ok((await served(200)) === true && /Deploy the photo Worker/.test(await served(404)) && deleted.length === 2, 'nothing is saved until the photo address serves the new folder')
const worker = fsm.readFileSync(new URL('../services/photo-worker/index.js', import.meta.url), 'utf8')
const allow = new RegExp(worker.match(/if \(!\/(.+?)\/\.test\(key\)\)/)[1])
ok(allow.test(S.keyFor(A, 's16')) && allow.test(`l/${A}/sheet.jpg`) && !allow.test('x/abc/f.jpg') && !allow.test(`a/${A}/../f.jpg`), 'the photo Worker serves both folders and nothing else')

// removing and replacing cars deletes their pictures
const kept = await run({ slot: ours })
ok(!kept.log.cleaned.length, 'a plain price update deletes no picture')
const moved = await run({ slot: { ...ours, photos: [`https://x.dev/l/${full.ex_key}/f.jpg`] } })
ok(moved.res.repaired === true && moved.log.cleaned.length === 1 && moved.log.cleaned[0].keep.join() === 'new-f,old-sheet', 'a car still in the expiring folder is moved, then the unused files are deleted')
const failedFix = await run({ slot: ours, gone: ['old-f'], photoError: 'HTTP 500' })
ok(!failedFix.log.cleaned.length, 'a failed fetch deletes nothing')
const other = await run({ slot: { ...ours, brand: 'NISSAN' } })
ok(other.log.cleaned.length === 1 && other.log.cleaned[0].keep.includes('new-f'), 'a replaced car leaves only the new pictures')

// ── basic equipment comes from the listing page, not from the sheet reading ──
const F = await import('../packages/core/src/features.ts')
const feat = (key, label, evidence = '') => ({ key, label, group: 'Other', source: 'unknown', evidence })
const keysOf = (list) => list.map((f) => f.key).sort().join()
const osakaPage = 'AAC AW PS PW TV Airbag Navigation Leather Sheet'
ok(keysOf(F.applyPageEquipment([feat('sunroof', 'Sunroof', 'サンルーフ')], osakaPage)) === 'leather', 'the wrong sunroof of the real Osaka car goes, and its leather comes from the page')
ok(keysOf(F.applyPageEquipment([feat('leather', 'Leather seats', '黒革')], 'AAC AW PS PW')) === '' && keysOf(F.applyPageEquipment([], 'AAC,Navi,SR,AW,Leather,PS,PW')) === 'leather,sunroof', 'sunroof and leather are what the page lists (USS writes SR)')
const extras = [feat('jbl', 'JBL audio', 'JBL'), feat('x:navigation_system', 'Navigation system', 'ナビ'), feat('x:tv_tuner', 'TV tuner', 'TV'), feat('x:abs', 'ABS', 'ABS'), feat('x:driver_airbag', 'driver airbag', '運転席エアバック'), feat('x:14_inch_alloy_wheels', '14-inch alloy wheels', '14インチアルミ'), feat('x:memory_navigation', 'memory navigation', 'メモリーナビ'), feat('x:smart_key', 'smart key', 'スマートキー'), feat('modellista', 'Modellista kit', 'モデリスタ'), feat('panoramic_roof', 'Panoramic roof', 'パノラマルーフ')]
ok(keysOf(F.applyPageEquipment(extras, 'AAC AW PS PW')) === 'jbl,modellista,x:14_inch_alloy_wheels,x:memory_navigation,x:smart_key', 'bare basic items go; the extras the seller wrote stay; no panoramic roof without a listed sunroof')
ok(F.applyPageEquipment(extras, 'AAC Sunroof').some((f) => f.key === 'panoramic_roof'), 'a panoramic roof stays when the page lists a sunroof')
ok(F.dropUnlisted('Sunroof\nModellista kit, leather seats\nSunroof not marked; ABS, airbags', 'AAC AW') === 'Modellista kit\nABS, airbags', 'buyer text does not speak of a sunroof or leather the page does not list')
ok(F.dropUnlisted('Sunroof and JBL\nLow mileage', 'SR') === 'Sunroof and JBL\nLow mileage', 'a listed sunroof may be spoken of')

const D2 = require('../services/scraper/lib/asnet/detail.js')
const carPage = (lot, eq, ac = 'AAC') => `<dl class="exhibitionNumber"><dt>Lot No.</dt><dd> <strong>${lot}</strong> </dd></dl><dl class="equipment"><dt>Equipment</dt><dd>  ${eq}\n </dd></dl><dl class="airConditioning"><dt>Air conditioner</dt><dd>${ac}</dd></dl>`
ok(D2.parseDetail(carPage('F551260634', 'ABS AW PS PW TV Airbag Navigation')).equipment === 'AAC ABS AW PS PW TV Airbag Navigation', 'the equipment line is read with the air conditioner')
ok(D2.parseDetail(carPage('X1', '', '')).equipment === '' && D2.parseDetail('<p>The search timed out</p>') === null, 'nothing listed is not the same as no car page')
const pageWith = (html) => ({ evaluate: async () => ({ html }) })
ok(D2.parseDetail(carPage('F1', 'Guarantee User&#x27;s manual &amp; &#39;A&#39;')).equipment === "AAC Guarantee User's manual & 'A'", 'codes in the equipment line become the characters')
for (const shown of ['F757603302 （Manage 0003891480）', 'F757603302 (Manage 0003891480)']) ok((await D2.fetchDetail(pageWith(carPage(shown, 'AW')), { lot_no: 'F757603302' })).equipment === 'AAC AW', 'a management number behind the lot number is not part of it: ' + shown)
ok((await D2.fetchDetail(pageWith(carPage('F7576033021 （Manage 1）', 'AW')), { lot_no: 'F757603302' })).error?.includes('another car'), 'a longer lot number is still another car')
ok((await D2.fetchDetail(pageWith(carPage('F999', 'AW')), { lot_no: 'F111' })).error?.includes('another car'), "another car's equipment is never taken")
ok((await D2.fetchDetail(pageWith(carPage('F111', 'AW')), { lot_no: 'F111' })).equipment === 'AAC AW', 'the right car page is used')
let asks = 0
const failing = D2.detailReader({ want: () => true, fetch: async () => { asks++; return { error: 'refused' } }, pause: 0, log: () => {} })
await failing.onPage(null, Array.from({ length: 40 }, (_, i) => ({ lot_no: 'L' + i })))
ok(asks === 5 && failing.count.stopped, 'after 5 failures in a row no more car pages are asked for')
const opened = []
const reader = D2.detailReader({ want: (r) => r.lot_no !== 'B', fetch: async (_, r) => ({ equipment: 'AW ' + r.lot_no }), onDetail: async (r) => opened.push(r.lot_no), pause: 0 })
const rowsHere = [{ lot_no: 'A' }, { lot_no: 'B' }, { lot_no: 'C' }]
await reader.onPage(null, rowsHere)
ok(opened.join() === 'A,C' && rowsHere[0].equipment === 'AW A' && rowsHere[1].equipment === undefined, 'only the wanted cars are opened, and each gets its own equipment')
const withEq = await (async () => { const { db, log } = fakeDb({ slot: ours }); await saveCar({ db, car: { ...full, equipment: 'AAC AW' }, write: true, isGone: async () => false, removePhotos: async () => {}, cleanup: async () => null, fetchPhotos: async () => ({ photos: ['n'], sheet: null, keys: [], error: null }) }); return log })()
ok(withEq.updates[0].equipment === 'AAC AW' && !('equipment' in (await run({ slot: ours })).log.updates[0]), 'a saved car gets the equipment when it was read, and keeps what it has otherwise')

// ── printed words the code used to throw away although they name the feature (real sheets, 30 Nov 2026) ──
for (const [name, words, key] of [['Rear entertainment system', 'リアエンターテイメントシステム', 'rear_entertainment'], ['Rear entertainment', 'Rエンター', 'rear_entertainment'], ['Ventilated seats', 'エアシート', 'ventilated_seats'], ['Heated seats', 'シート/ヒーター', 'heated_seats'], ['360 camera', '全周囲カメラ', 'surround_camera'], ['Power tailgate', '電動リアゲート', 'power_tailgate']]) {
  ok(F.normalizeFeatures([{ name, evidence: words }]).some((f) => f.key === key), `${words} is kept as ${key}`)
}
ok(!F.normalizeFeatures([{ name: 'Ventilated seats', evidence: 'エアコン' }]).length && !F.normalizeFeatures([{ name: 'JBL audio', evidence: 'ナビ' }]).length, 'words that do not name the feature still do not prove it')

// ── several features written in one phrase, and features the reading forgot to list ──
const keys7 = F.writtenFeatures(['MOP（デジタルインナーミラー・サンルーフ・ヘッドアップディスプレイ）☆全方位カメラ☆14インチコネクトナビ/TV', '☆両側パワースライド☆セーフティセンス☆ブラインドスポットモニター☆合皮シート/ヒーター/ベンチレーション/パワーシート☆']).map((f) => f.key)
ok(['digital_mirror', 'sunroof', 'head_up_display', 'surround_camera', 'large_display', 'power_sliding_doors', 'safety_package', 'blind_spot', 'ventilated_seats', 'power_seats'].every((k) => keys7.includes(k)), 'every feature of a real packed line is found (car 7871a0ff)')
ok(F.writtenFeatures(['左右独立ムーンルーフ・BSM']).some((f) => f.key === 'blind_spot') && F.writtenFeatures(['全周囲カメラ/フロントカメラ/サイドカメラ/スマートキー/キーレスエントリー']).map((f) => f.key).sort().join() === 'front_camera,side_camera,smart_key,surround_camera', 'two or more in one phrase')
ok(F.writtenFeatures(['ドラレコ欠品', 'ETC不良', 'スマートキー後日送り', '左Rアルミホイール傷', 'デジタルインナーミラー割れ']).length === 0, 'missing, broken, damaged or sent-later things are not features')
ok(!F.writtenFeatures(['Navigation etc.', '現状車']).some((f) => f.key === 'etc') && F.writtenFeatures(['ビルトインETC2.0']).some((f) => f.key === 'etc'), 'the toll reader ETC is not the word "etc."')
ok(F.writtenFeatures(['電動リアゲート/全周囲カメラ/フロントカ', 'メラ/サイドカメラ']).some((f) => f.key === 'front_camera'), 'a word broken over two printed lines is found')
ok(F.writtenFeatures(['ﾌﾞﾗｲﾝﾄﾞｽﾎﾟｯﾄﾓﾆﾀｰ']).some((f) => f.key === 'blind_spot'), 'half-width katakana counts')
ok(F.normalizeFeatures([{ name: 'Back camera', evidence: 'リヤビューモニター' }]).some((f) => f.key === 'x:back_camera') && !F.normalizeFeatures([{ name: 'JBL audio', evidence: 'プレミアムサウンド' }]).length, 'common equipment in an unknown spelling is kept as its own tag; a brand still needs its printed name')
ok(F.applyPageEquipment(F.writtenFeatures(['サンルーフ・本革シート・BSM']), 'AAC AW').map((f) => f.key).join() === 'blind_spot', 'sunroof and leather found in the lines still follow the listing equipment')

// ── several cars read at the same time ──
const P = require('../services/scraper/lib/parallel.js')
const nap = (ms) => new Promise((done) => setTimeout(done, ms))
async function pool(items, parallel, { copies = 0, stopAfter = 0 } = {}) {
  let running = 0, stop = false
  const log = { most: 0, started: [], done: [], aloneAtFirst: true, firstReadDone: false }
  await P.runPool(items, async (i) => {
    running++; log.started.push(i); log.most = Math.max(log.most, running)
    if (!log.firstReadDone && running > 1) log.aloneAtFirst = false
    await nap(3)
    running--; log.done.push(i)
    if (stopAfter && log.done.length >= stopAfter) stop = true
    if (i < copies) return { alone: true }
    log.firstReadDone = true
    return {}
  }, { parallel, stopped: () => stop })
  return log
}
const thirty = Array.from({ length: 30 }, (_, i) => i)
let pl = await pool(thirty, 6)
ok(pl.most === 6 && pl.done.length === 30 && new Set(pl.started).size === 30, 'six at a time, every car once')
ok(pl.aloneAtFirst, 'the first reading is made alone, so the instructions are cached once')
pl = await pool(thirty, 6, { copies: 4 })
ok(pl.aloneAtFirst && pl.done.length === 30, 'copied cars (no Claude call) do not count as the first reading')
pl = await pool(thirty, 1)
ok(pl.most === 1 && pl.done.join() === thirty.join(), '--parallel 1 reads one after another, in order')
pl = await pool(thirty, 6, { stopAfter: 8 })
ok(pl.started.length <= 8 + 6 && pl.started.length >= 8, 'after a stop nothing new is started')
ok((await pool([], 6)).done.length === 0 && (await pool([1], 6)).done.length === 1, 'no cars, or one car')
let calls = 0
const busy = Object.assign(new Error('429 {"type":"error","error":{"type":"rate_limit_error"}}'), { status: 429 })
ok((await P.patiently(async () => { if (++calls < 3) throw busy; return 'read' }, { wait: 1, log: () => {} })) === 'read' && calls === 3, 'a "too many requests" answer is waited out')
calls = 0
await P.patiently(async () => { calls++; throw new Error('400 credit balance is too low') }, { wait: 1, log: () => {} }).catch(() => {})
ok(calls === 1, 'other errors are not tried again')
calls = 0
await P.patiently(async () => { calls++; throw busy }, { wait: 1, log: () => {} }).catch(() => {})
ok(calls === 4, 'it gives up after four tries')

console.log(fails ? `\n${fails} FAILED` : '\nALL PASSED')
process.exit(fails ? 1 : 0)
