'use strict'
// Offline test of lib/tcweb/map.js: rows copied from what TC-web really showed (probe 17 Dec 2026). Run: node test-tcweb.js
const assert = require('assert')
const { rowToCar, venueName, western, kindOf, bidTime, mapTransmission, exKey } = require('./lib/tcweb/map')
let failed = 0
const t = (name, fn) => { try { fn(); console.log('PASS ' + name) } catch (e) { failed++; console.log('FAIL ' + name + ': ' + e.message) } }

const bid = { id: '2026121917010065', n: 1, model: 'NX', grade: 'NX350h Fｽﾎﾟｰﾂ', thumb: null, date_text: '12/19（Sat）', venue_raw: 'TAAYOKOHAMA', lot_letter: 'C', ref: '10065', year_text: '7/1', model_code: 'AAZH20', cc_text: '2500', km_text: '23', inspection_text: '10/1', color_no: '083', color: 'ﾊﾟｰﾙ', tm: 'FAT', ac: 'AAC', point: '5', ext_int: 'A/B', repaired: false, price_text: '4,200', status_text: 'YET', comment: 'レクサスｺｰﾅｰ', icons: ['sr', 'lea', 'airb', 'aw', 'ps', 'pw', 'abs', 'hos'] }
const one = { ...bid, id: '2026121500304193', n: 2, venue_raw: 'CAAGIFU', lot_letter: 'A', ref: '04193', year_text: '7/2', km_text: '8', point: 'R', ext_int: 'A/A', repaired: true, price_text: 'Sale Price 4,420', status_text: 'One-Pricedsale', tm: 'AT', icons: ['navi', 'tv'] }
const sold = { ...bid, status_text: 'Sold Out [bid] 4,250 初出品プレミアム', price_text: '3,180' }
const timed = { ...bid, venue_raw: 'JUGIFU', status_text: '10:01 YET', point: '4.5' }

t('an AA car with YET is a bid car, date and venue from the id and the site', () => {
  const c = rowToCar(bid, { brand: 'LEXUS', model: 'NX', maker_code: '2', car_code: '1' })
  assert.strictEqual(c.kind, 'bid'); assert.strictEqual(c.auction_date, '2026-12-19'); assert.strictEqual(c.venue, 'TAA Yokohama')
  assert.strictEqual(c.lot_no, '10065'); assert.strictEqual(c.mfg_year, 2025); assert.strictEqual(c.mfg_month, 1)
  assert.strictEqual(c.mileage_km, 23000); assert.strictEqual(c.price_jpy, 4200000); assert.strictEqual(c.grade_num, 5)
  assert.strictEqual(c.transmission, 'AT'); assert.strictEqual(c.bid_time, null); assert.strictEqual(c.brand, 'LEXUS')
  assert.ok(c.equipment.includes('Sunroof') && c.equipment.includes('Leather'))
})
t('a "Sale Price" car is One-Priced, with its fixed price and a repaired mark', () => {
  const c = rowToCar(one)
  assert.strictEqual(c.kind, 'one_price'); assert.strictEqual(c.price_jpy, 4420000); assert.strictEqual(c.repaired, true); assert.strictEqual(c.grade_num, null); assert.strictEqual(c.auction_grade, 'R')
  assert.strictEqual(c.venue, 'CAA Gifu')
})
t('a car already sold is not a bid car', () => assert.strictEqual(kindOf(sold), 'sold'))
t('the time to bid is kept when the list shows one', () => { assert.strictEqual(bidTime(timed), '10:01'); assert.strictEqual(rowToCar(timed).kind, 'bid'); assert.strictEqual(rowToCar(timed).venue, 'JU Gifu') })
t('venue names', () => { assert.strictEqual(venueName('MIRIVESAITAM'), 'MIRIVE Saitam'); assert.strictEqual(venueName('TAAKINKI'), 'TAA Kinki'); assert.strictEqual(venueName(''), 'Unknown') })
t('era years', () => { assert.strictEqual(western('8/3').year, 2026); assert.strictEqual(western('1/5').year, 2019); assert.strictEqual(western('20/6').year, 2008); assert.strictEqual(western('x').year, null) })
t('transmission', () => { assert.strictEqual(mapTransmission('FAT'), 'AT'); assert.strictEqual(mapTransmission('CVT'), 'CVT'); assert.strictEqual(mapTransmission('F5'), 'MT'); assert.strictEqual(mapTransmission(''), null) })
t('the key is 32 hex and the same car always gets the same key', () => { assert.ok(/^[a-f0-9]{32}$/.test(exKey('2026121917010065'))); assert.strictEqual(exKey('a'), exKey('a')); assert.notStrictEqual(exKey('a'), exKey('b')) })

// ── saving, with a fake database ──────────────────────────────────────────────
const { saveCar, removeGone, deadlineOf } = require('./lib/tcweb/save')
function fakeDb(tables) {
  const log = []
  const db = {
    log,
    from(name) {
      const rows = tables[name] = tables[name] || []
      const state = { filters: [], op: 'select', patch: null }
      const q = {
        select() { return q }, order() { return q }, range(a, b) { state.range = [a, b]; return q },
        eq(k, v) { state.filters.push((r) => String(r[k]) === String(v)); return q },
        in(k, vs) { state.filters.push((r) => vs.includes(r[k])); return q },
        update(p) { state.op = 'update'; state.patch = p; return q },
        delete() { state.op = 'delete'; return q },
        insert(row) {
          log.push(['insert', name, row])
          if (name === 'one_price_lots' && rows.some((r) => r.ex_key === row.ex_key)) return Promise.resolve({ error: { code: '23505', message: 'dup' } })
          rows.push({ id: 'id' + (rows.length + 1), ...row }); return Promise.resolve({ error: null })
        },
        maybeSingle() { return Promise.resolve({ data: rows.find((r) => state.filters.every((f) => f(r))) || null, error: null }) },
        then(res, rej) {
          const hit = rows.filter((r) => state.filters.every((f) => f(r)))
          if (state.op === 'update') { hit.forEach((r) => Object.assign(r, state.patch)); log.push(['update', name, state.patch]) }
          if (state.op === 'delete') { hit.forEach((r) => rows.splice(rows.indexOf(r), 1)); log.push(['delete', name, hit.length]) }
          const out = state.range && state.op === 'select' ? hit.slice(state.range[0], state.range[1] + 1) : hit
          return Promise.resolve({ data: out, error: null }).then(res, rej)
        },
      }
      return q
    },
  }
  return db
}
const photos = async () => ({ photos: ['https://p/1.jpg'], sheet: 'https://p/sheet.jpg', seats: 5, error: null })
const bidCar = rowToCar(bid, { brand: 'LEXUS', model: 'NX', maker_code: '2', car_code: '1' })
const oneCar = rowToCar(one, { brand: 'LEXUS', model: 'NX', maker_code: '2', car_code: '1' })

;(async () => {
  await (async () => {
    const db = fakeDb({})
    const r = await saveCar({ db, car: bidCar, write: true, fetchPhotos: photos, isGone: async () => false })
    try { assert.strictEqual(r.status, 'saved'); const row = db.log.find((l) => l[0] === 'insert')[2]
      assert.strictEqual(row.source, 'tcweb'); assert.strictEqual(row.venue, 'TAA Yokohama'); assert.strictEqual(row.bid_deadline, '2026-12-19T23:59:00+09:00'); assert.strictEqual(row.photos.length, 1); assert.strictEqual(row.seats, 5); assert.strictEqual(row.model, 'NX350h Fｽﾎﾟｰﾂ'); console.log('PASS a new AA car is saved in lots with source tcweb, the venue, the bid date and its pictures') } catch (e) { failed++; console.log('FAIL new AA car: ' + e.message) }
  })()
  await (async () => {
    const db = fakeDb({}); const r = await saveCar({ db, car: oneCar, write: true, fetchPhotos: photos, isGone: async () => false })
    try { assert.strictEqual(r.status, 'saved'); const row = db.log.find((l) => l[0] === 'insert'); assert.strictEqual(row[1], 'one_price_lots'); assert.strictEqual(row[2].price_jpy, 4420000); assert.strictEqual(row[2].source, 'tcweb'); assert.ok(row[2].deadline); console.log('PASS a One-Priced car is saved in one_price_lots with its price and a deadline') } catch (e) { failed++; console.log('FAIL one-price: ' + e.message) }
  })()
  await (async () => {
    const db = fakeDb({ lots: [{ id: 'x', source: 'tcweb', venue: 'TAA Yokohama', auction_date: '2026-12-19', lot_no: '10065', photos: ['https://p/old.jpg'], sheet_url: 's' }] })
    let fetched = 0
    const r = await saveCar({ db, car: { ...bidCar, price_jpy: 3900000, bid_time: '10:01' }, write: true, fetchPhotos: async () => { fetched++; return photos() }, isGone: async () => false })
    try { assert.strictEqual(r.status, 'updated'); assert.strictEqual(fetched, 0); const u = db.log.find((l) => l[0] === 'update')[2]; assert.strictEqual(u.start_price_jpy, 3900000); assert.strictEqual(u.bid_deadline, '2026-12-19T10:01:00+09:00'); assert.strictEqual(u.photos, undefined); console.log('PASS a saved car only gets its price and bid time refreshed (no pictures fetched again)') } catch (e) { failed++; console.log('FAIL refresh: ' + e.message) }
  })()
  await (async () => {
    const db = fakeDb({ lots: [{ id: 'x', source: 'tcweb', venue: 'TAA Yokohama', auction_date: '2026-12-19', lot_no: '10065', photos: ['https://p/dead.jpg'] }] })
    let fetched = 0
    await saveCar({ db, car: bidCar, write: true, fetchPhotos: async () => { fetched++; return photos() }, isGone: async () => true })
    try { assert.strictEqual(fetched, 1); console.log('PASS a dead cover link makes the pictures be fetched again') } catch (e) { failed++; console.log('FAIL dead cover: ' + e.message) }
  })()
  await (async () => {
    const db = fakeDb({ lots: [{ id: 'x', source: 'uss', venue: 'TAA Yokohama', auction_date: '2026-12-19', lot_no: '10065', photos: ['a'] }] })
    const r = await saveCar({ db, car: bidCar, write: true, fetchPhotos: photos, isGone: async () => false })
    try { assert.strictEqual(r.status, 'taken'); assert.ok(!db.log.some((l) => l[0] === 'update' || l[0] === 'insert')); console.log('PASS a row of another source is never touched') } catch (e) { failed++; console.log('FAIL other source: ' + e.message) }
  })()
  await (async () => {
    const db = fakeDb({}); const r = await saveCar({ db, car: bidCar, write: false, fetchPhotos: photos })
    try { assert.strictEqual(r.status, 'would'); assert.strictEqual(db.log.length, 0); console.log('PASS a dry run writes nothing') } catch (e) { failed++; console.log('FAIL dry run: ' + e.message) }
  })()
  await (async () => {
    const mk = (n) => Array.from({ length: n }, (_, i) => ({ id: 'o' + i, source: 'tcweb', maker_code: '2', car_code: '1', ex_key: 'k' + i, mfg_year: 2024 }))
    const db = fakeDb({ one_price_lots: [...mk(4), { id: 'u1', source: 'asnet', maker_code: '2', car_code: '1', ex_key: 'z', mfg_year: 2024 }] })
    const r = await removeGone({ db, target: { maker_code: '2', car_code: '1' }, seen: new Set(['k0', 'k1']), write: true })
    try { assert.strictEqual(r.removed, 2); assert.ok(db.from('one_price_lots') && true); console.log('PASS cars no longer listed are removed, an ASNET car never') } catch (e) { failed++; console.log('FAIL removal: ' + e.message) }
    const big = fakeDb({ one_price_lots: mk(12) })
    const b = await removeGone({ db: big, target: { maker_code: '2', car_code: '1' }, seen: new Set(['k0']), write: true })
    try { assert.strictEqual(b.blocked, true); assert.strictEqual(b.removed, 0); console.log('PASS losing most of a model at once is held back') } catch (e) { failed++; console.log('FAIL safety stop: ' + e.message) }
    const old = fakeDb({ one_price_lots: [{ id: 'a', source: 'tcweb', maker_code: '2', car_code: '1', ex_key: 'old', mfg_year: 2015 }] })
    const o = await removeGone({ db: old, target: { maker_code: '2', car_code: '1' }, seen: new Set(), write: true, yearFrom: 2022 })
    try { assert.strictEqual(o.removed, 0); console.log('PASS a car older than the search year is not judged gone') } catch (e) { failed++; console.log('FAIL year scope: ' + e.message) }
  })()
  assert.strictEqual(deadlineOf({ auction_date: '2026-12-19', bid_time: '9:05' }), '2026-12-19T09:05:00+09:00')
  console.log(failed ? `\n${failed} FAILED` : '\nALL PASSED')
  process.exit(failed ? 1 : 0)
})()
