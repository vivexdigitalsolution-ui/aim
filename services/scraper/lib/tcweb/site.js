'use strict'

/**
 * lib/tcweb/site.js — everything that drives the TC-web pages in the browser: sign in, open the Search page, choose make and model, search, turn pages.
 * What is known of the site comes from the files the probe saved (tcweb-probe.js, out/tcweb/):
 *   - one ID can be used by ONE browser at a time: a second sign-in shows "Someone has already logged in" and [Log-In] signs the first one out
 *   - a page cannot be opened by its address ("Application error"): the site's own menu function linkOpen('<path>') is run instead
 *   - Search page = /app/en/preinspection/CarMakerSelect.do : auction sites (Select All), One-Priced box, Stock box, make list, model list, Year / Score boxes
 */

const { extractCars, pageCount } = require('./extract')

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const SEARCH_PAGE = '/app/en/preinspection/CarMakerSelect.do'

/** Signs in. If the ID is open somewhere else this stops, unless takeOver is true: then that other browser is signed out. */
async function login(page, { takeOver = false } = {}) {
  const { TCWEB_URL: url, TCWEB_NUMBER: num, TCWEB_ID: id, TCWEB_PASS: pass } = process.env
  if (!url || !num || !id || !pass) throw new Error('Put TCWEB_URL, TCWEB_NUMBER, TCWEB_ID and TCWEB_PASS in .env first')
  console.log('LOGIN START')
  await page.goto(url, { waitUntil: 'domcontentloaded' })
  await page.fill('#kainNo', num); await page.fill('#kainTantoId', id); await page.fill('#password', pass)
  await Promise.all([page.waitForLoadState('domcontentloaded').catch(() => {}), page.press('#password', 'Enter')])
  await sleep(5000)
  if (await page.getByText('already logged', { exact: false }).count().catch(() => 0)) {
    if (!takeOver) throw new Error('TC-web says this ID is already signed in elsewhere. Run again with --take-over to sign that one out (whoever uses the ID now is signed out)')
    console.log('this ID was signed in elsewhere: signing that one out (--take-over)')
    await Promise.all([page.waitForLoadState('domcontentloaded').catch(() => {}), page.click('#compulsionLogin')])
  }
  await page.waitForSelector('a[href*="linkOpen("]', { timeout: 60000 })
  console.log('LOGIN SUCCESS')
}

/** runs the site's own linkOpen('<path>') in whichever page part has it */
async function menu(page, path) {
  const ran = await Promise.all(page.frames().map((f) => f.evaluate((u) => (typeof linkOpen === 'function' ? (linkOpen(u), true) : false), path).catch(() => false)))
  if (!ran.some(Boolean)) throw new Error('the site menu (linkOpen) was not found: signed out? see out/tcweb/after-login.html for the normal page')
}

async function openSearch(page) {
  await menu(page, SEARCH_PAGE)
  await page.waitForSelector('#btnSearchCarMaker', { timeout: 60000 })
  await sleep(2500)
}

/** Step 1: all AA auction sites + One-Priced ticked, Stock left unticked (the two things the probe showed to work), then the Year / Score boxes */
async function setupFilters(page, { yearFrom, yearTo, scoreFrom } = {}) {
  await page.click('a[href*="selectAllHall()"]'); await sleep(1500)
  if (!(await page.locator('#onePriceBox').isChecked())) await page.check('#onePriceBox', { force: true })
  if (await page.locator('#stockOnePriceBox').isChecked()) await page.uncheck('#stockOnePriceBox', { force: true })
  for (const [value, field] of [[yearFrom, 'fromNnens'], [yearTo, 'toNnens'], [scoreFrom, 'fromNtencd']]) if (value) await page.selectOption(`select[name="${field}"]`, String(value))
}

const norm = (s) => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '')

/** the makes on the page: [{ code, name }] */
const listMakers = (page) => page.evaluate(() => [...document.querySelectorAll('input[name="carMakerArr"]')].map((i) => ({ code: i.value, name: (i.parentElement.querySelector('span')?.textContent || i.id || '').trim(), id: i.id })))

/** the models of the ticked make(s): [{ code, name }] */
const listModels = (page) => page.evaluate(() => [...document.querySelectorAll('input[name="syasyu2"]')].map((i) => {
  // the Search page's model boxes have no alt text: the name is the label, "NX (749)" = name and number of cars
  const label = i.parentElement.textContent.replace(/\s+/g, ' ').trim()
  const count = label.match(/\((\d+)\)\s*$/)
  return { code: i.value, name: (i.getAttribute('alt') || label.replace(/\s*\(\d+\)\s*$/, '')).trim(), label, count: count ? Number(count[1]) : null }      // count = cars of this model under the filters set so far
}))

async function chooseMake(page, { code, name }) {
  const makers = await listMakers(page)
  const m = makers.find((x) => (code && x.code === String(code)) || (!code && norm(x.name) === norm(name)))
  if (!m) throw new Error(`make not on TC-web: ${code || name}`)
  await page.locator(`input[name="carMakerArr"][value="${m.code}"]`).check({ force: true })
  await sleep(4000)
  return m
}

async function chooseModel(page, { code, name }) {
  let models = []
  for (let i = 0; i < 6 && !models.length; i++) { models = await listModels(page); if (!models.length) await sleep(1500) }
  const m = models.find((x) => (code && x.code === String(code)) || (!code && norm(x.name) === norm(name)))
  if (!m) throw new Error(`model not on TC-web: ${code || name} (it has: ${models.slice(0, 12).map((x) => x.name).join(', ')}${models.length > 12 ? ' ...' : ''})`)
  await page.locator(`input[name="syasyu2"][value="${m.code}"]`).check({ force: true })
  await sleep(2000)
  return m
}

/** presses the search button; resolves to the number of result pages (0 = nothing found) */
async function search(page) {
  await page.click('#btnSearchCarMaker')
  const found = await page.waitForSelector('table.favmove a[href*="popDetail("]', { timeout: 60000 }).then(() => true).catch(() => false)
  await sleep(2000)
  return found ? page.evaluate(pageCount) : 0
}

/** reads every result page; onPage(cars, pageNo) is awaited for each. @returns all cars */
async function readAll(page, pages, { maxPages = 0, onPage = () => {} } = {}) {
  const all = []
  const last = maxPages ? Math.min(pages, maxPages) : pages
  for (let p = 1; p <= last; p++) {
    if (p > 1) {
      const firstBefore = all[all.length - 1]?.id
      await page.evaluate((n) => changePage(n), p)
      for (let i = 0; i < 40; i++) {      // up to 60 s for the new page
        await sleep(1500)
        const cars = await page.evaluate(extractCars).catch(() => [])
        if (cars.length && cars[0].id !== firstBefore && !all.some((a) => a.id === cars[0].id)) break
      }
    }
    const cars = await page.evaluate(extractCars)
    if (!cars.length) throw new Error(`result page ${p} was empty`)
    all.push(...cars)
    await onPage(cars, p)      // may open cars and save them: the list page stays as it is meanwhile
  }
  return all
}

/**
 * Opens one car (the site opens it in a window) and reads what the list lacks.
 * @returns {{ sheet: string|null, photos: string[], seats: number|null, recycle: number|null }}  links are paths on the site, used with the signed-in browser
 */
async function readDetail(page, n, { download = false, first = [] } = {}) {
  const [pop] = await Promise.all([page.context().waitForEvent('page', { timeout: 30000 }).catch(() => null), page.evaluate((i) => popDetail(i), n)])
  if (!pop) throw new Error('the car window did not open')
  try {
    await pop.waitForLoadState('domcontentloaded').catch(() => {})
    await pop.waitForSelector('img[src*="/data/img/"], img[src*="carImageFile"]', { timeout: 30000 }).catch(() => {})
    const info = await pop.evaluate(() => {
      const srcs = [...document.querySelectorAll('img')].map((i) => i.getAttribute('src') || '')
      const body = document.body.innerText.replace(/\s+/g, ' ')
      const n = (re) => { const m = body.match(re); return m ? Number(m[1].replace(/,/g, '')) : null }
      return {
        sheet: srcs.find((s) => /carImageFile\.do\?path=.*\/A\/A/.test(s)) || null,
        photos: [...new Set(srcs.filter((s) => /^\/data\/img\/\d{8}\/\d{3}\/[B-Z]\//.test(s)))],
        seats: n(/Seats\s*[:：]\s*(\d+)/), recycle: n(/Recycle\s*[:：]\s*([\d,]+)/),
      }
    })
    if (download) {
      // The site hands a picture only to a request that comes from a car page (its address goes along, and the login). A request made from outside gets 403.
      // So each file is fetched by the car window itself, which is what the browser does for the pictures it shows.
      const grab = async (u) => {
        const b64 = await pop.evaluate(async (url) => {
          const r = await fetch(url, { credentials: 'include' })
          if (r.status === 404) return null
          if (!r.ok) throw new Error('picture answered ' + r.status)
          const bytes = new Uint8Array(await r.arrayBuffer())
          let bin = ''
          for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000))
          return btoa(bin)
        }, u)
        return b64 ? Buffer.from(b64, 'base64') : null
      }
      info.sheetData = info.sheet ? await grab(info.sheet) : null
      info.photoData = []
      // The page shows 93x70 thumbnails (..._1.jpg). The big viewer of the site loads the same picture as ..._6.jpg (1024x768) and the sheet as ..._7.jpg (800x800),
      // both through the carImageFile address. A missing file is answered with a few bytes and status 200, so only a real picture counts; if there is none the small file is kept.
      const grabTry = async (u) => { try { return await grab(u) } catch { return null } }
      const isPicture = (b) => !!b && b.length > 1500 && b[0] === 0xff && b[1] === 0xd8
      const SIZED = /_\d\.jpg$/
      const big = async (path, n) => { const got = SIZED.test(path) ? await grabTry('/app/common/carImageFile.do?path=' + path.replace(SIZED, `_${n}.jpg`)) : null; return isPicture(got) ? got : null }
      let bigOk = 0
      const seenPic = new Set()      // the list's cover (..._3.jpg) and the car page's own first thumbnail (..._1.jpg) are the same picture: only the letter and number before the size count
      for (const path of [...first, ...info.photos]) {
        const same = path.replace(/_\d\.jpg$/, '')
        if (seenPic.has(same)) continue
        seenPic.add(same)
        let data = await big(path, 6)
        if (data) bigOk++
        else data = await grab(path)      // the thumbnail itself
        if (data) info.photoData.push({ path, data })
      }
      const largeSheet = info.sheet ? await big(info.sheet.replace(/^.*path=/, ''), 7) : null
      if (largeSheet) info.sheetData = largeSheet
      info.sizeUsed = bigOk ? `large (${bigOk} of ${info.photoData.length} pictures)` : 'thumbnail'
    }
    return info
  } finally { await pop.close().catch(() => {}) }
}

module.exports = { login, menu, openSearch, setupFilters, listMakers, listModels, chooseMake, chooseModel, search, readAll, readDetail, sleep, norm, SEARCH_PAGE }
