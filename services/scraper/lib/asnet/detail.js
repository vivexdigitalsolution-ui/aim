'use strict'

/**
 * lib/asnet/detail.js — one car's own page, for what the list does not give: the Equipment line (basic equipment is taken from the
 * page, never read off the sheet). It is asked for the way the site's own script does it, without opening the window, and only while
 * the car's row is on the list page that is showing.
 */

const { decode } = require('./map')

const key = (lot) => String(lot || '').toUpperCase().replace(/\s+/g, '')

/**
 * @returns {{lotNo:string, equipment:string}|null} null when this is not a car page. equipment is the air conditioner and the Equipment
 * line, e.g. "AAC ABS AW PS PW TV Airbag Navigation"; '' when the page lists nothing.
 */
function parseDetail(html) {
  const field = (cls) => {
    const m = String(html || '').match(new RegExp(`<dl class="${cls}">[\\s\\S]*?<dd>([\\s\\S]*?)</dd>`))
    return m ? decode(m[1].replace(/<[^>]*>/g, ' ')).replace(/\s+/g, ' ').trim() : null
  }
  const lotNo = field('exhibitionNumber'), equipment = field('equipment')
  if (!lotNo || equipment === null) return null
  // some cars show a management number behind the lot number: "F757603302 （Manage 0003891480）"
  return { lotNo: key(lotNo.split(/[(（]/)[0]), equipment: [field('airConditioning'), equipment].filter(Boolean).join(' ') }
}

/** Runs in the ASNET list page: asks for the page of the car whose row shows this lot number. */
function askInPage(lot) {
  const lotOf = (tr) => Array.from(tr.querySelector('td.exhibitionNumber ul li')?.childNodes || []).filter((n) => n.nodeType === 3).map((n) => n.textContent.replace(/\s+/g, '')).join('')
  const tr = Array.from(document.querySelectorAll('tr[data-key]')).find((r) => lotOf(r) === lot)
  if (!tr) return { error: 'the car is not on the page that is showing' }
  const data = window.getRequestDetailData(window.$(tr))
  return new Promise((resolve) => {
    const give = (answer) => { clearTimeout(timer); resolve(answer) }
    const timer = setTimeout(() => give({ error: 'no answer after 60 seconds' }), 60000)
    window.sendAjaxPopup('detail', 'detail', data, (r) => give({ html: r.Data }), (r) => give({ error: r?.Header?.Message || 'refused' }), () => give({ error: 'the request failed' }))
  })
}

/** @returns {{equipment:string}|{error:string}} */
async function fetchDetail(page, row) {
  let answer
  try { answer = await page.evaluate(askInPage, row.lot_no) } catch (e) { return { error: e.message.split('\n')[0] } }
  if (answer.error) return { error: answer.error }
  const car = parseDetail(answer.html)
  if (!car) return { error: 'the answer is not a car page' }
  // another car's equipment must never be saved
  if (car.lotNo !== key(row.lot_no)) return { error: `the page shows another car (${car.lotNo})` }
  return { equipment: car.equipment }
}

const GIVE_UP_AFTER = 5      // failures in a row: something is wrong, stop asking instead of asking hundreds of times

/** A reader of car pages for one search: puts row.equipment on the rows `want` chooses. A failure leaves the row without it. */
function detailReader({ want, onDetail, fetch = fetchDetail, pause = 500, log = console.log }) {
  const count = { read: 0, failed: 0, stopped: false }
  let inARow = 0
  const onPage = async (page, rows) => {
    for (const row of rows) {
      if (count.stopped) return
      if (!want(row)) continue
      const r = await fetch(page, row)
      if (r.error) {
        count.failed++; inARow++
        log(`    equipment not read for lot ${row.lot_no}: ${r.error}`)
        if (inARow >= GIVE_UP_AFTER) { count.stopped = true; log(`    ${GIVE_UP_AFTER} car pages failed in a row: no more are asked for in this search`) }
      } else {
        inARow = 0; count.read++
        row.equipment = r.equipment
        await onDetail?.(row)
      }
      if (pause) await new Promise((done) => setTimeout(done, pause))
    }
  }
  return { onPage, count }
}

module.exports = { parseDetail, fetchDetail, detailReader }
