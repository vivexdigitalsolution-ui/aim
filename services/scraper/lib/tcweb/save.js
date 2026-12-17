'use strict'

/**
 * lib/tcweb/save.js — saves one TC-web car, and removes the One-Priced cars TC-web no longer lists.
 * The database and the photo download are handed in, so it can be tested offline.
 *
 *   bid        -> `lots`            unique: venue + auction_date + lot_no
 *   one_price  -> `one_price_lots`  unique: ex_key
 * Only rows with source = 'tcweb' are ever changed or deleted. A car whose slot holds a row of another source is left alone ('taken').
 * A car that is already saved only gets its live fields refreshed (price, time to bid, last seen); its pictures are fetched again only when it has none,
 * or when the saved cover link is dead.
 */

const JST = '+09:00'
const UNIQUE_VIOLATION = '23505'

/** date + time of the bid (Japan time). The list gives no time for most cars: then the end of that day, as USS rows do. */
function deadlineOf(car) {
  if (!car.auction_date) return null
  const t = /^\d{1,2}:\d{2}$/.test(car.bid_time || '') ? `${car.bid_time.padStart(5, '0')}:00` : '23:59:00'
  return `${car.auction_date}T${t}${JST}`
}

/** "NX" + "NX350h F SPORT" -> "NX350h F SPORT" (no doubled model name), "ES" + "300h" -> "ES 300h" */
function fullModel(model, grade) {
  const m = String(model || '').trim(), g = String(grade || '').trim()
  if (!g) return m
  if (g.toUpperCase().startsWith(m.toUpperCase())) return g
  return `${m} ${g}`
}

function lotRecord(car) {
  return {
    ex_key: car.ex_key, venue: car.venue, auction_date: car.auction_date, lot_no: car.lot_no, bid_deadline: deadlineOf(car),
    brand: car.brand, maker_code: car.maker_code, car_code: car.car_code, model: fullModel(car.model, car.grade), model_family: car.model, model_code: car.model_code,
    grade: car.auction_grade, grade_num: car.grade_num, interior_grade: car.interior_grade, mfg_year: car.mfg_year, mfg_month: car.mfg_month,
    mileage_km: car.mileage_km, engine_cc: car.engine_cc, transmission: car.transmission, color: car.color, start_price_jpy: car.price_jpy,
    equipment: car.equipment, seats: car.seats ?? null, sales_points: car.sales_points, inspection_until: car.inspection_until, source: 'tcweb',
  }
}

function onePriceRecord(car) {
  return {
    ex_key: car.ex_key, venue: car.venue, deadline: deadlineOf(car),
    brand: car.brand, maker_code: car.maker_code, car_code: car.car_code, model: String(car.model || '').trim() || fullModel(car.model, car.grade), grade: car.grade, model_code: car.model_code,
    mfg_year: car.mfg_year, mfg_month: car.mfg_month, mileage_km: car.mileage_km, engine_cc: car.engine_cc, transmission: car.transmission, color: car.color,
    auction_grade: car.auction_grade, price_jpy: car.price_jpy, price_masked: false, equipment: car.equipment, seats: car.seats ?? null,
    sales_points: car.sales_points, inspection_until: car.inspection_until, source: 'tcweb',
  }
}

/** true only when the picture host clearly answers "not found" */
async function coverGone(url, get = fetch) {
  try { return (await get(url, { method: 'HEAD', signal: AbortSignal.timeout(15000) })).status === 404 } catch { return false }
}

/**
 * @param {object} o
 * @param {object} o.db            Supabase client
 * @param {object} o.car           from rowToCar() (with .kind 'bid' | 'one_price')
 * @param {boolean} o.write        false = dry run
 * @param {() => Promise<{photos:string[], sheet:string|null, seats?:number|null, error?:string|null}>} o.fetchPhotos
 * @param {(url:string) => Promise<boolean>} [o.isGone]
 * @returns {Promise<{status:'would'|'saved'|'updated'|'taken'|'failed', message?:string}>}
 */
async function saveCar({ db, car, write, fetchPhotos, isGone = coverGone, force = false }) {
  if (!write) return { status: 'would' }
  const one = car.kind === 'one_price'
  const table = one ? 'one_price_lots' : 'lots'
  const find = db.from(table).select('id,source,photos,sheet_url')
  const found = await (one ? find.eq('ex_key', car.ex_key) : find.eq('venue', car.venue).eq('auction_date', car.auction_date).eq('lot_no', car.lot_no)).maybeSingle()
  if (found.error) return { status: 'failed', message: 'database: ' + found.error.message }      // not knowing what is saved = do not write
  const old = found.data
  if (old && old.source !== 'tcweb') return { status: 'taken', message: `a ${old.source} car holds this place` }

  const has = Array.isArray(old?.photos) && old.photos.length > 0
  const need = force || !has || await isGone(old.photos[0])
  const fresh = need ? await fetchPhotos() : null
  const pics = fresh && !fresh.error ? { photos: fresh.photos, sheet_url: fresh.sheet } : {}
  const live = one ? { price_jpy: car.price_jpy, deadline: deadlineOf(car), last_seen_at: new Date().toISOString() } : { start_price_jpy: car.price_jpy, bid_deadline: deadlineOf(car) }
  const seats = fresh?.seats != null ? { seats: fresh.seats } : {}

  if (old) {
    const { error } = await db.from(table).update({ ...live, maker_code: car.maker_code, car_code: car.car_code, ...(one ? { model: String(car.model || '').trim() || undefined } : { model_family: car.model }), ...pics, ...seats }).eq('id', old.id).eq('source', 'tcweb')
    if (error) return { status: 'failed', message: 'database: ' + error.message }
    return { status: 'updated', ...(fresh?.error ? { message: 'pictures not fetched: ' + fresh.error } : {}) }
  }
  const base = one ? onePriceRecord(car) : lotRecord(car)
  const { error } = await db.from(table).insert({ ...base, photos: pics.photos || [], sheet_url: pics.sheet_url || null, ...seats, ...(one ? { last_seen_at: new Date().toISOString() } : {}) })
  if (!error) return { status: 'saved', ...(fresh?.error ? { message: 'saved without pictures (fetched again next run): ' + fresh.error } : {}) }
  if (error.code === UNIQUE_VIOLATION) return { status: 'taken', message: 'saved by another run just now' }
  return { status: 'failed', message: 'database: ' + error.message }
}

/** More than this many AND more than half of a model's saved One-Priced cars disappearing at once looks like a broken search, not sales. */
const MANY = 5

/**
 * Removes the saved One-Priced cars of one model that a COMPLETE read no longer found. Call it only after every result page was read.
 * @param {Set<string>} seen   ex_key of every One-Priced car on those pages
 * @param {number|null} yearFrom   cars older than the search's Year filter were not looked for, so they are not removed
 */
async function removeGone({ db, target, seen, write, yearFrom = null, allowMany = false }) {
  const saved = []
  for (let from = 0; ; from += 1000) {
    let q = db.from('one_price_lots').select('id,ex_key,mfg_year').eq('source', 'tcweb').eq('maker_code', String(target.maker_code)).eq('car_code', String(target.car_code)).order('id').range(from, from + 999)
    const { data, error } = await q
    if (error) return { saved: 0, gone: [], removed: 0, blocked: false, error: error.message }
    saved.push(...data)
    if (data.length < 1000) break
  }
  const inScope = saved.filter((c) => !yearFrom || !c.mfg_year || c.mfg_year >= Number(yearFrom))
  const gone = inScope.filter((c) => !seen.has(c.ex_key))
  const result = { saved: inScope.length, gone, removed: 0, blocked: !allowMany && gone.length > MANY && gone.length * 2 > inScope.length }
  if (!write || result.blocked) return result
  for (let i = 0; i < gone.length; i += 100) {
    const ids = gone.slice(i, i + 100).map((c) => c.id)
    const { error } = await db.from('one_price_lots').delete().eq('source', 'tcweb').in('id', ids)
    if (error) return { ...result, error: error.message }
    result.removed += ids.length
  }
  return result
}

module.exports = { saveCar, removeGone, deadlineOf, fullModel, lotRecord, onePriceRecord, coverGone }
