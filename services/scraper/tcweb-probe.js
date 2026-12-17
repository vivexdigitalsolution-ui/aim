'use strict'
/**
 * TC-web probe: LOOKS ONLY. It saves what the site shows (HTML and a picture) into out/tcweb/ so the scraper can be written from the real pages.
 * Nothing is bid, saved to the database or changed on the site.
 *
 *   node tcweb-probe.js --page-only      open the sign-in page only (no login detail used) and save it
 *   node tcweb-probe.js [--take-over]    sign in (--take-over: if the ID is already signed in elsewhere, press Log-In and sign that one out), then save the first page after sign-in and list its menu links
 *   node tcweb-probe.js --take-over --open /app/en/preinspection/CarMakerSelect.do --open /app/en/oneprice/CarMakerSelect.do   after sign-in, open these pages and save each
 *   ... --maker LEXUS --model NX         on the last page opened: tick the maker, save the model list, tick the model, press the search button and save the result
 *   ... --all-aa --one-priced        (Search page) press Select All for the auction sites and tick One-Priced; Stock stays unticked
 *   ... --detail 1 --next              after the search: open the 1st car in its window and save it; go to page 2 of the list and save it
 *   ... --no-stock --year-from 2022 --score-from 45   untick Stock one-price, and set Year from 2022 / Score from 4.5 before the search
 *   node tcweb-probe.js --click "One-Priced STOCK"   after sign-in, click the menu item with this text and save that page too
 *
 * .env (this folder):  TCWEB_URL=<the address of the TC-web sign-in page>   TCWEB_NUMBER=   TCWEB_ID=   TCWEB_PASS=
 */
require('dotenv').config()
const fs = require('fs')
const path = require('path')
const { chromium } = require('playwright')

const OUT = path.join(__dirname, 'out', 'tcweb')
const has = (f) => process.argv.includes(f)
const arg = (f) => { const i = process.argv.indexOf(f); return i > -1 ? process.argv[i + 1] : null }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

async function save(page, name) {
  fs.mkdirSync(OUT, { recursive: true })
  await page.screenshot({ path: path.join(OUT, name + '.png'), fullPage: true }).catch(() => {})
  const frames = page.frames()
  for (let i = 0; i < frames.length; i++) {
    const html = await frames[i].content().catch(() => '')
    fs.writeFileSync(path.join(OUT, `${name}${i ? '-frame' + i : ''}.html`), html)
  }
  console.log(`saved ${name}: ${frames.length} page part(s), url ${page.url().split('?')[0]}`)   // no query: it can hold the Number and ID
}

/** the fields and buttons on the page, so the sign-in code can be written against the real names */
async function describe(page) {
  for (const f of page.frames()) {
    const items = await f.evaluate(() => [...document.querySelectorAll('input,button,select,a')].slice(0, 120).map((e) => ({
      tag: e.tagName.toLowerCase(), type: e.type || '', id: e.id || '', name: e.name || '', text: (e.innerText || e.value || e.alt || '').trim().slice(0, 40),
    }))).catch(() => [])
    for (const i of items) if (i.tag !== 'a' || i.text) console.log(`  ${i.tag} type=${i.type} id=${i.id} name=${i.name} "${i.text}"`)
  }
}

async function main() {
  const url = process.env.TCWEB_URL
  if (!url) throw new Error('Put TCWEB_URL (the TC-web sign-in page address) in .env first')
  const browser = await chromium.launch({ headless: false, slowMo: 80 })
  const page = await browser.newPage()
  page.setDefaultTimeout(60000); page.setDefaultNavigationTimeout(60000)
  try {
    await page.goto(url, { waitUntil: 'domcontentloaded' })
    await sleep(3000)
    await save(page, 'login')
    await describe(page)
    if (has('--page-only')) return
    const { TCWEB_NUMBER: num, TCWEB_ID: id, TCWEB_PASS: pass } = process.env
    if (!num || !id || !pass) throw new Error('Put TCWEB_NUMBER, TCWEB_ID and TCWEB_PASS in .env first')
    // the sign-in page (seen in out/tcweb/login.html): boxes #kainNo (Number), #kainTantoId (ID), #password; the Login button is a picture that runs loginAction()
    await page.fill('#kainNo', num); await page.fill('#kainTantoId', id); await page.fill('#password', pass)
    console.log('typed the sign-in details (not shown); pressing Login')
    await Promise.all([page.waitForLoadState('domcontentloaded').catch(() => {}), page.press('#password', 'Enter')])
    await sleep(6000)
    // "Someone has already logged in with same ID": the site lets only one browser use an ID. [Log-In] makes THIS browser the user and signs the other one out.
    const already = await page.getByText('already logged', { exact: false }).count().catch(() => 0)
    if (already) {
      await save(page, 'already-logged-in')
      if (!has('--take-over')) throw new Error('TC-web says this ID is already signed in elsewhere. Run again with --take-over to sign that one out and use this browser (anyone using the ID now will be signed out)')
      console.log('ID already signed in elsewhere: pressing Log-In (--take-over)')
      await Promise.all([page.waitForLoadState('domcontentloaded').catch(() => {}), page.click('#compulsionLogin')])      // a picture link with no text (see out/tcweb/already-logged-in.html): found by its id
      await sleep(6000)
    }
    let opened = 0
    await save(page, 'after-login')
    await describe(page)
    for (const o of process.argv.reduce((l, x, i, all) => (all[i - 1] === '--open' ? [...l, x] : l), [])) {      // --open /app/en/oneprice/CarMakerSelect.do  (repeat --open for several pages)
      // the site refuses a typed address ("Application error"): its own menu runs linkOpen('<path>'), so the same is done here
      if (opened++) { await page.goBack({ waitUntil: 'domcontentloaded' }).catch(() => {}); await sleep(3000) }      // back to the top page, the way a person returns
      const ran = await Promise.all(page.frames().map((f) => f.evaluate((u) => (typeof linkOpen === 'function' ? (linkOpen(u), true) : false), o).catch(() => false)))
      if (!ran.some(Boolean)) throw new Error('linkOpen() not found on the page: the menu works differently, see out/tcweb/after-login.html')
      await sleep(5000)
      await save(page, 'open-' + o.replace(/^\/app\/en\//, '').replace(/\W+/g, '-').toLowerCase())
      await describe(page)
    }
    // --maker LEXUS [--model NX]: on the page just opened, tick the maker, look at the model list, tick the model and press the search button (only looks at the result)
    if (arg('--maker')) {
      // filters (names seen in out/tcweb/maker-ticked.html): Year = fromNnens / toNnens, Score = fromNtencd / toNtencd (60 = 6, 50 = 5, 45 = 4.5 ...), Stock one-price = #stockOnePriceBox
      // the Search page (menu "Search", /app/en/preinspection/CarMakerSelect.do): --all-aa presses "Select All" for the auction sites, --one-priced ticks the One-Priced box (Stock is unticked there by default)
      if (has('--all-aa')) { await page.click('a[href*="selectAllHall()"]'); await sleep(1500); console.log('all auction sites selected') }
      if (has('--one-priced')) { await page.check('#onePriceBox', { force: true }); await sleep(1000); console.log('One-Priced ticked') }
      if (has('--no-stock') && await page.locator('#stockOnePriceBox').isChecked()) await page.click('#stockOnePriceBox'), console.log('Stock one-price unticked: only the auction-listed One-Priced cars')
      for (const [flag, field] of [['--year-from', 'fromNnens'], ['--year-to', 'toNnens'], ['--score-from', 'fromNtencd']]) if (arg(flag)) { await page.selectOption(`select[name="${field}"]`, arg(flag)); console.log(`${field} = ${arg(flag)}`) }
      await page.check('#' + arg('--maker').toUpperCase(), { force: true })
      await sleep(4000)
      await save(page, 'maker-ticked')
      const sel = await page.locator('#syasyuSelect').evaluate((e) => ({ tag: e.tagName, html: e.outerHTML.slice(0, 1500) })).catch(() => null)
      console.log('model list element:', sel ? sel.tag : 'not found')
      if (sel) console.log(sel.html.slice(0, 700))
      if (arg('--model')) {
        const opt = page.locator('#syasyuSelect option', { hasText: arg('--model') }).first()
        if (await opt.count()) await opt.click(); else await page.locator('#syasyuSelect').getByText(arg('--model')).first().click()
        await sleep(3000)
        await save(page, 'model-ticked')
        // the page's own scripts can tick boxes again while the maker and model are chosen: set Stock last and say what the boxes are right before searching
        if (has('--no-stock')) await page.uncheck('#stockOnePriceBox', { force: true })
        console.log('before the search: One-Priced box =', await page.locator('#onePriceBox').isChecked(), ', Stock one-price box =', await page.locator('#stockOnePriceBox').isChecked())
        await page.click('#btnSearchCarMaker')
        await sleep(10000)
        await save(page, 'results')
        await describe(page)
        // --detail 1: open the 1st car of the list (the site opens it in a new window) and save it;  --next: go to page 2 of the list and save it
        if (arg('--detail')) {
          const [pop] = await Promise.all([page.context().waitForEvent('page', { timeout: 30000 }).catch(() => null), page.evaluate((n) => popDetail(n), Number(arg('--detail')))])
          if (!pop) throw new Error('no car window opened: the popDetail() call did not open one')
          await pop.waitForLoadState('domcontentloaded').catch(() => {}); await sleep(6000)
          await save(pop, 'detail-' + arg('--detail')); await describe(pop); await pop.close()
        }
        if (has('--next')) {
          await page.evaluate(() => changePage(2)); await sleep(8000)
          await save(page, 'results-page2')
        }
      }
    }
    if (arg('--click')) {
      await page.getByText(arg('--click'), { exact: false }).first().click()
      await sleep(6000)
      await save(page, 'clicked-' + arg('--click').replace(/\W+/g, '-').toLowerCase())
      await describe(page)
    }
  } finally { setTimeout(() => process.exit(0), 200); await browser.close().catch(() => {}) }
}
main().catch((e) => { console.error(e.message); process.exit(1) })
