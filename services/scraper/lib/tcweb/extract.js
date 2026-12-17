'use strict'

/**
 * lib/tcweb/extract.js — reads the cars of one TC-web result page. It runs INSIDE the browser page (page.evaluate), so it uses no outside variable.
 *
 * Layout seen in out/tcweb/results.html (17 Dec 2026): table.favmove in #resultList holds, for every car, three rows:
 *   1. a row with the thumbnail and the model + grade (a link popDetail(n)); its first cell holds the car's id in currentUpdateFvrt('<id>,1')
 *   2. the 10 data cells: date + site | lot letter + ref | year | model code + cc | km + inspection | colour no + colour | T/M + A/C | point + ext/int | price | status
 *   3. the dealer's comment and the equipment icons (icon_<name>_on = the car has it)
 * The id is 16 digits: date (8) + site (3) + ref (5), and it is what every picture link is built from.
 */
function extractCars() {
  const clean = (t) => String(t || '').replace(/\xa0/g, ' ').replace(/\s+/g, ' ').trim()
  const text = (e) => (e ? clean(e.textContent) : '')
  const table = document.querySelector('table.favmove')
  if (!table) return []
  const rows = [...table.querySelectorAll(':scope > tbody > tr')]
  const out = []
  let head = null
  rows.forEach((tr, i) => {
    const link = tr.querySelector(':scope > td.blue a[href*="popDetail("]')
    if (link && tr.children.length < 10) {
      const id = (tr.innerHTML.match(/currentUpdateFvrt\('(\d{16}),/) || [])[1] || null
      const span = link.querySelector('span')
      const model = clean([...link.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join(' '))
      head = { id, n: Number((link.getAttribute('href').match(/popDetail\((\d+)\)/) || [])[1]), model, grade: text(span), thumb: tr.querySelector('img[src*="/data/img/"]')?.getAttribute('src') || null }
      return
    }
    if (tr.children.length === 10 && head && tr.querySelector('a[href*="popDetail("]')) {
      const c = [...tr.children]
      const lines = (td) => [...td.childNodes].map((n) => n.textContent.replace(/\xa0/g, ' ').trim()).filter(Boolean)
      const price = c[8], status = c[9]
      const next = rows[i + 1]
      const icons = next ? [...next.querySelectorAll('img[src*="_on."]')].map((im) => (im.getAttribute('src').match(/icon_([a-z0-9]+)_on/) || [])[1]).filter(Boolean) : []
      const siteBox = c[0].querySelector('div')
      out.push({
        ...head,
        date_text: clean([...c[0].childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join(' ')),
        venue_raw: text(siteBox),
        lot_letter: text(c[1].querySelector('div > div:nth-child(2)')) || '',
        ref: text(c[1].querySelector('a')),
        year_text: text(c[2]),
        model_code: text(c[3].querySelector('span')),
        cc_text: lines(c[3]).slice(-1)[0] || '',
        km_text: lines(c[4])[0] || '', inspection_text: lines(c[4])[1] || '',
        color_no: lines(c[5])[0] || '', color: lines(c[5])[1] || '',
        tm: lines(c[6])[0] || '', ac: lines(c[6])[1] || '',
        point: lines(c[7])[0] || '', ext_int: lines(c[7])[1] || '', repaired: !!c[7].querySelector('img[src*="repair"]'),
        price_text: text(price), status_text: text(status),
        comment: next ? text(next.children[0]) : '',
        icons,
      })
      head = null
    }
  })
  return out
}

/** how many result pages there are, read from the text "1 / 2 next" above the list; 1 when it is not shown */
function pageCount() {
  const m = document.body.innerText.replace(/\s+/g, ' ').match(/(\d+)\s*\/\s*(\d+)\s*next/i)
  return m ? Number(m[2]) : 1
}

module.exports = { extractCars, pageCount }
