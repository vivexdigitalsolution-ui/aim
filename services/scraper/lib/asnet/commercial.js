'use strict'

/**
 * lib/asnet/commercial.js — is this make/model a commercial vehicle (van, truck, pick-up, bus, kei work vehicle)?
 * Pure: names only. Passenger MPVs and wagons (Hiace Wagon, Alphard, Every Wagon, Caravan Wagon) are NOT commercial.
 */

// a model whose name carries one of these words is a work vehicle
const WORDS = /\b(VAN|TRUCK|CARGO|PICK ?UP|MICRO ?BUS|BUS|COACH|COMMUTER|CADDIE|CAB CHASSIS|ROUTE VAN)\b/i
// models that are commercial under any name (no "van" in the name)
const NAMES = [
  'HIJET', 'ACTY', 'MINICAB', 'SAMBAR', 'CARRY', 'SUPER CARRY', 'BONGO', 'DYNA', 'TOYOACE', 'TOWNACE', 'LITEACE', 'PROBOX', 'SUCCEED',
  'COASTER', 'HIACE', 'REGIUS', 'HILUX', 'CARAVAN', 'ATLAS', 'CANTER', 'ELF', 'HINO RANGER', 'CLIPPER', 'NV100', 'NV200', 'NV350',
  'VANETTE', 'TRANSPORTER', 'EVERY', 'N-VAN', 'ATRAI', 'DAMAS', 'LABO',
]
// but these look like the names above and are passenger vehicles
const PASSENGER = [
  'HIACE WAGON', 'CARAVAN WAGON', 'EVERY WAGON', 'EVERY LANDY', 'ATRAI WAGON', 'NV200VANETTE WAGON', 'NV200 VANETTE WAGON', 'CLIPPER RIO', 'NV100CLIPPER RIO',
  'BONGO FRIENDEE', 'LITEACE NOAH', 'TOWNACE NOAH', 'SUCCEED WAGON', 'PROBOX WAGON', 'HIACE REGIUS',
  'GRAND HIACE', 'GRANACE', 'HILUX SURF', 'CARAVAN ELGRAND', 'DELICA D:5', 'DELICA D:3', 'DELICA D:2', 'DELICA MINI', 'DELICA SPACE GEAR', 'DELICA STAR WAGON',
]
const key = (s) => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
const PASSENGER_KEYS = new Set(PASSENGER.map(key))
const NAME_KEYS = NAMES.map(key)

function isCommercial(brand, model) {
  const m = String(model || '').toUpperCase().trim()
  if (!m) return false
  if (PASSENGER_KEYS.has(key(m))) return false
  if (WORDS.test(m)) return true
  return NAME_KEYS.some((n) => key(m) === n || key(m).startsWith(n))
}

module.exports = { isCommercial }
