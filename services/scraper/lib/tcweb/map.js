'use strict'

/**
 * lib/tcweb/map.js — turns one row read by extract.js into a car for our tables. Pure: no browser, no database.
 *
 *   bid        an AA auction car (YET = not sold yet)           -> table `lots`
 *   one_price  an AA One-Priced car ("Sale Price")              -> table `one_price_lots`
 *   sold       a car whose auction is over ("Sold Out ...")     -> not saved here (the price history is a separate job)
 */

const crypto = require('crypto')

/** a key that names nothing: the car's photo link shows it. date + site + ref are unique over TC-web. */
const exKey = (id) => crypto.createHash('sha256').update('t|' + String(id)).digest('hex').slice(0, 32)

// The site's own short names ("TAAYOKOHAMA", "CAAGIFU", "JUTOKYO", "MIRIVESAITAM") -> "TAA Yokohama", "CAA Gifu", "JU Tokyo", "MIRIVE Saitam".
const HOUSES = ['MIRIVE', 'BAYAUC', 'ORIX', 'ARAI', 'HERO', 'TAA', 'CAA', 'NAA', 'SAA', 'LAA', 'IMA', 'JU', 'LUM', 'NPS']
function venueName(raw) {
  const v = String(raw || '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '')
  if (!v) return 'Unknown'
  const house = HOUSES.find((h) => v.startsWith(h))
  const rest = house ? v.slice(house.length) : ''
  const title = (s) => s.charAt(0) + s.slice(1).toLowerCase()
  return house ? (rest ? `${house} ${title(rest)}` : house) : title(v)
}

/** "7/1" -> { year: 2025, month: 1 }. The list shows only the era year: 1-8 is Reiwa (2019-2026), 9-31 Heisei (1989-2019), above that Showa. */
function western(text) {
  const m = String(text || '').match(/^(\d{1,2})(?:\/(\d{1,2}))?/)
  if (!m) return { year: null, month: null }
  const y = Number(m[1])
  return { year: y <= 8 ? 2018 + y : y <= 31 ? 1988 + y : 1925 + y, month: m[2] ? Number(m[2]) : null }
}

const money = (t) => { const m = String(t || '').match(/\d[\d,]*/); return m ? Number(m[0].replace(/,/g, '')) * 1000 : null }      // "4,200" (x1000 yen) -> 4200000
const num = (t) => { const s = String(t || '').replace(/,/g, '').trim(); const n = Number(s); return s !== '' && Number.isFinite(n) ? n : null }

function mapTransmission(raw) {
  const t = String(raw || '').trim().toUpperCase()
  if (!t) return null
  if (t.includes('CVT')) return 'CVT'
  if (/^[FICD]?AT$/.test(t)) return 'AT'
  if (/MT$|^[FCI]?[3-7]$/.test(t)) return 'MT'
  return t
}

const EQUIPMENT = { navi: 'Navi', tv: 'TV', sr: 'Sunroof', lea: 'Leather', airb: 'Airbag', aw: 'Alloy wheels', ps: 'Power steering', pw: 'Power windows', abs: 'ABS', hos: 'Warranty book' }

/** @returns {'bid'|'one_price'|'sold'|'other'} */
function kindOf(row) {
  const s = String(row.status_text || '')
  if (/One-?Priced/i.test(s) || /Sale Price/i.test(row.price_text || '')) return 'one_price'
  if (/Sold|Passed|Unsold|Withdr|Cancel/i.test(s)) return 'sold'
  if (/YET/i.test(s) || /^\s*\d{1,2}:\d{2}/.test(s)) return 'bid'
  return 'other'
}

/** "10:01 YET" -> "10:01" (the time the car comes up); null when the list gives none */
const bidTime = (row) => (String(row.status_text || '').match(/(\d{1,2}:\d{2})/) || [])[1] || null

/**
 * @param {object} row     from extractCars()
 * @param {object} target  { brand, maker_code, car_code, model }  (the saved target: names come from it, as for USS and ASNET)
 */
function rowToCar(row, target = {}) {
  const id = String(row.id || '')
  const date = id.length === 16 ? `${id.slice(0, 4)}-${id.slice(4, 6)}-${id.slice(6, 8)}` : null
  const { year, month } = western(row.year_text)
  const score = String(row.point || '').trim()
  const km = num(row.km_text)
  return {
    kind: kindOf(row),
    tc_id: id,
    ex_key: exKey(id),
    venue: venueName(row.venue_raw),
    auction_date: date,
    bid_time: bidTime(row),
    lot_no: String(row.ref || '').trim(),
    lot_letter: row.lot_letter || null,
    brand: target.brand || null,
    model: target.model || row.model || null,
    grade: row.grade || null,
    model_code: row.model_code || null,
    mfg_year: year, mfg_month: month,
    mileage_km: km != null ? km * 1000 : null,
    engine_cc: num(row.cc_text),
    transmission: mapTransmission(row.tm),
    color: row.color || null,
    auction_grade: score || null,
    grade_num: /^\d+(\.\d)?$/.test(score) ? Number(score) : null,
    interior_grade: row.ext_int || null,
    repaired: !!row.repaired,
    price_jpy: money(row.price_text),
    equipment: (row.icons || []).map((k) => EQUIPMENT[k]).filter(Boolean).join(', ') || null,
    sales_points: row.comment || null,
    inspection_until: row.inspection_text || null,
    maker_code: target.maker_code ?? null, car_code: target.car_code ?? null,
    thumb: row.thumb || null,
    popup: row.n,
  }
}

module.exports = { exKey, venueName, western, money, mapTransmission, kindOf, bidTime, rowToCar, EQUIPMENT }
