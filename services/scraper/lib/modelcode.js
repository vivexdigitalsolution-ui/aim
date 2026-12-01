'use strict'

/**
 * lib/modelcode.js — the full model code (3BA-AGH40W) from two sources (agreed 1 Dec 2026):
 *   the FRONT part (3BA) is only on the auction sheet: it is taken from the reading, even when handwritten or unclear;
 *   the BACK part (AGH40W) is the scraped listing's: the sheet is compared with it, and the listing's is the one kept.
 * When the sheet's back part is clearly another code, the two are still joined and the car is flagged to check the sheet.
 */

/** One way of writing a code: ordinary letters and digits, one hyphen ("６BA－FL5", "3DA~GDJ250W" and "3BA AGH40W" are all written so). */
const cleanCode = (s) => String(s || '').normalize('NFKC').toUpperCase().trim()
  .replace(/[~〜～ー−‐‑‒–—―]/g, '-').replace(/\s+/g, '-').replace(/[^A-Z0-9-]/g, '').replace(/-{2,}/g, '-').replace(/^-|-$/g, '')

// the emission letters before the hyphen: 3BA, 6AA, 5BA, 3DA (a digit 3 to 9 and two letters), DBA, CBA, ZAA (three letters), GF, TA (older)
const FRONT = /^([3-9][A-Z]{2}|[A-Z]{3}|[A-Z]{2})$/

function splitCode(code) {
  const i = code.indexOf('-')
  const front = i > 0 ? code.slice(0, i) : ''
  return i > 0 && FRONT.test(front) ? { front, back: code.slice(i + 1) } : { front: null, back: code }
}

// letters and digits that look alike on a poor or handwritten sheet
const alike = (s) => s.replace(/-/g, '').replace(/[OQD]/g, '0').replace(/[IL]/g, '1').replace(/Z/g, '2').replace(/S/g, '5').replace(/B/g, '8')

function oneOff(a, b) {
  if (Math.abs(a.length - b.length) > 1) return false
  let i = 0
  while (i < a.length && i < b.length && a[i] === b[i]) i++
  const rest = (x, skip) => x.slice(i + skip)
  return rest(a, 1) === rest(b, 1) || rest(a, 1) === rest(b, 0) || rest(a, 0) === rest(b, 1)
}

/** the same code as far as a reading can tell: look-alike letters, one character, or up to two letters more or less at the end */
function sameBack(a, b) {
  const x = alike(a), y = alike(b)
  if (!x || !y) return false
  const [short, long] = x.length <= y.length ? [x, y] : [y, x]
  return x === y || (short.length >= 3 && long.startsWith(short) && long.length - short.length <= 2) || (short.length >= 4 && oneOff(x, y))
}

/**
 * @param {string|null} listing  the scraped model code
 * @param {string|null} sheet    the code the reading found in the sheet's 型式 box
 * @param {string|null} chassis  the chassis number read, which is sometimes taken for the model code
 * @returns {{ code: string|null, check: string|null }} code = the full code (null: nothing better than the listing); check = why a person should look
 */
function mergeModelCode(listing, sheet, chassis = null) {
  const have = splitCode(cleanCode(listing))
  let read = cleanCode(sheet)
  if (read && read === cleanCode(chassis)) read = ''
  const got = splitCode(read)
  if (!have.back) return { code: read || null, check: null }
  if (have.front) {
    // the listing already has the whole code
    const check = got.front && got.front !== have.front && sameBack(got.back, have.back) ? `model code: sheet shows ${read}, listing ${cleanCode(listing)} (the listing's is used)` : null
    return { code: have.front + '-' + have.back, check }
  }
  if (!got.front) return { code: null, check: null }
  return { code: got.front + '-' + have.back, check: sameBack(got.back, have.back) ? null : `model code: sheet read ${read}, listing ${have.back} (the listing's back part is used)` }
}

module.exports = { mergeModelCode, cleanCode, splitCode }
