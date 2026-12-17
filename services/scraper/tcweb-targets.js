'use strict'

/**
 * tcweb-targets.js — build the TC-web scrape targets from the USS targets (bid and One price).
 *
 *   node tcweb-targets.js --take-over            DRY RUN: reads TC-web's make and model lists, shows what would be added (out/tcweb-targets-plan.csv)
 *   node tcweb-targets.js --cached               DRY RUN from the lists saved by the last run (no sign-in)
 *   node tcweb-targets.js --write [--cached]     adds the missing targets (a target that exists is left alone)
 *
 * One TC-web target per model (lot_type 'bid', source 'tcweb'): its search returns the AA auction cars and the AA One-Priced cars together.
 * Years and scores are copied from the USS targets of that model (the widest). Commercial vehicles (vans, trucks, buses ...) are left out.
 * Needs migration 162 for --write.
 */

require('dotenv').config()
const fs = require('fs')
const path = require('path')
const { chromium } = require('playwright')
const supabase = require('./lib/db')
const site = require('./lib/tcweb/site')
const { nameKey, matchModels, onAsnet, stripCount } = require('./lib/asnet/map')
const { isCommercial } = require('./lib/asnet/commercial')

const has = (f) => process.argv.includes(f)
const WRITE = has('--write')
const CACHE = path.join(__dirname, 'out', 'tcweb-catalog.json')

async function readAll(query) {
  const out = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await query().range(from, from + 999)
    if (error) throw new Error(error.message)
    out.push(...data)
    if (data.length < 1000) return out
  }
}

/**
 * Where one of our models sits on TC-web: { make, models } = TC-web make and the names to look for (matched by letters and digits only).
 * TC-web files things differently from ASNET: Mercedes AMG cars are models of MERCEDES BENZ named "E-CLASS(M AMG)", Jeep is its own make,
 * Alpina cars are the BMW models "B5" / "D3", all MINI cars are one model "MINI", Abarth is its own make.
 */
function route(brand, model) {
  const b = String(brand || '').trim().toUpperCase(), m = stripCount(model).toUpperCase()
  if (b === 'MERCEDES AMG') return { make: 'MERCEDES BENZ', models: [`${m}(M AMG)`, `${m}(AMG)`, `${m} AMG`] }
  if (b === 'MERCEDES MAYBACH') return { make: 'MERCEDES BENZ', models: [`${m}(MAY BACH)`] }
  if (b === 'CHRYSLER JEEP') return m.startsWith('JEEP ') ? { make: 'JEEP', models: [m.slice(5)] } : { make: 'CHRYSLER', models: [m] }
  if (b === 'MINI') return { make: 'MINI', models: ['MINI'] }
  if (b === 'DS AUTOMOBILES') return { make: 'CITROEN', models: [m, `${m}(DS)`] }
  if (b === 'BMW ALPINA') return { make: 'BMW', models: [m.replace(/^(ALPINA )?/, '')] }
  if (b === 'ASTON MARTIN') return { make: 'OTHER IMPORTS', models: [m, `${m} SUPERLEGGERA`] }      // TC-web has no Aston Martin make: its cars are models of OTHER IMPORTS
  if (b === 'MCLAREN') return m === 'GT' ? { make: 'OTHER IMPORTS', models: [] } : { make: 'OTHER IMPORTS', models: [m] }      // OTHER IMPORTS has a plain "GT" of many makes: not used
  if (b === 'ABARTH') return { make: 'ABARTH', models: [m, m.replace(/^F/, ''), `ABARTH ${m}`, ...(m.startsWith('695') ? ['ABARTH 695'] : [])] }
  const a = onAsnet(brand, model)
  return { make: a.brand, models: [a.model] }
}

/** the widest of each setting over the USS targets that land on the same TC-web model */
function merge(list) {
  const nums = (t) => (t.scores || []).map(Number).filter((n) => Number.isFinite(n) && n > 0)
  const years = list.map((t) => t.year_from).filter((y) => y != null)
  const open = list.some((t) => !nums(t).length)
  return {
    year_from: years.length < list.length ? null : Math.min(...years),
    year_to: list.some((t) => t.year_to == null) ? null : Math.max(...list.map((t) => t.year_to)),
    scores: open ? null : [...new Set(list.flatMap((t) => (t.scores || []).map(String)))],
  }
}

/** TC-web's makes with their models: { name, code, cars:[{code,name}] } per make we need */
async function readCatalog(wanted) {
  const browser = await chromium.launch({ headless: false, slowMo: 40 })
  const page = await browser.newPage()
  page.setDefaultTimeout(60000); page.setDefaultNavigationTimeout(60000)
  const out = {}
  try {
    await site.login(page, { takeOver: has('--take-over') })
    await site.openSearch(page)
    out._makers = (await site.listMakers(page)).map((m) => m.name)      // every make TC-web has, to see which of ours are filed under another name
    for (const name of wanted) {
      await site.openSearch(page)
      let make
      try { make = await site.chooseMake(page, { name }) } catch { console.log(`  make not on TC-web: ${name}`); continue }
      const models = await site.listModels(page)
      out[nameKey(make.name)] = { name: make.name, code: make.code, cars: models.map((m) => ({ code: m.code, name: m.name })) }
      console.log(`  ${make.name}: ${models.length} models`)
    }
  } finally { await browser.close().catch(() => {}) }
  return out
}

async function main() {
  const uss = await readAll(() => supabase.from('scrape_targets').select('*').eq('source', 'uss').in('lot_type', ['bid', 'one_price']).eq('enabled', true).order('id'))
  const have = await readAll(() => supabase.from('scrape_targets').select('maker_code,car_code').eq('source', 'tcweb').eq('lot_type', 'bid')).catch((e) => { console.log('(no tcweb targets yet: ' + e.message + ')'); return [] })
  const exists = new Set(have.map((t) => t.maker_code + '|' + t.car_code))

  const wantedMakes = [...new Set([...uss.map((t) => route(t.brand_name, t.model_name).make), 'OTHER IMPORTS'])]
  let catalog
  if (has('--cached')) {
    if (!fs.existsSync(CACHE)) throw new Error('No saved lists yet: run once without --cached')
    catalog = JSON.parse(fs.readFileSync(CACHE, 'utf8'))
  } else {
    console.log(`reading the model lists of ${wantedMakes.length} makes from TC-web ...`)
    catalog = await readCatalog(wantedMakes)
    fs.mkdirSync(path.dirname(CACHE), { recursive: true }); fs.writeFileSync(CACHE, JSON.stringify(catalog, null, 2))
  }

  const skipped = [], missing = [], byModel = new Map()
  for (const t of uss) {
    const label = `${t.brand_name} ${t.model_name}`
    if (isCommercial(t.brand_name, t.model_name)) { skipped.push(label); continue }
    const at = route(t.brand_name, t.model_name)
    const mk = catalog[nameKey(at.make)]
    if (!mk) { missing.push(label + '  (make not on TC-web)'); continue }
    const { keep } = matchModels(mk.name, at.models, mk.cars)
    if (!keep.length) { missing.push(label); continue }
    for (const car of keep) {
      const key = mk.code + '|' + car.code
      const e = byModel.get(key) || byModel.set(key, { maker_code: mk.code, maker: mk.name, car_code: car.code, car: car.name, from: [] }).get(key)
      e.from.push(t)
    }
  }

  const rows = []
  for (const e of byModel.values()) {
    if (isCommercial(e.maker, e.car)) { skipped.push(`${e.maker} ${e.car}  (TC-web name)`); continue }
    const w = merge(e.from)
    // cars are saved under OUR make and model name (as USS and ASNET cars), not TC-web's: "MERCEDES AMG" / "E-CLASS", not "MERCEDES BENZ" / "E-CLASS(M AMG)"
    // our model name only when one of ours lands here; when several do (all MINI cars, the Land Cruisers) each car keeps TC-web's own model name
    const names = [...new Set(e.from.map((t) => stripCount(t.model_name).toUpperCase()))]
    const ours = { brand_name: e.from[0].brand_name, model: names.length === 1 ? names[0] : e.car }
    rows.push({ label: `${ours.brand_name} / ${ours.model} (bid)`, lot_type: 'bid', source: 'tcweb', maker_code: e.maker_code, car_code: e.car_code, brand_name: ours.brand_name, model_name: ours.model,
      year_from: w.year_from, year_to: w.year_to, scores: w.scores, enabled: true, _from: e.from.map((t) => t.model_name).join(' + '), _tc: `${e.maker} ${e.car}` })
  }
  const add = rows.filter((r) => !exists.has(r.maker_code + '|' + r.car_code))

  const csv = ['make,tcweb_model,year_from,scores,from_uss_models,status']
  for (const r of rows) csv.push([r.brand_name, r.model_name + ' = ' + r._tc, r.year_from ?? '', (r.scores || []).join(' '), r._from, exists.has(r.maker_code + '|' + r.car_code) ? 'already there' : 'new'].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(','))
  fs.writeFileSync(path.join(__dirname, 'out', 'tcweb-targets-plan.csv'), csv.join('\n'))

  console.log(`\nUSS targets on (bid and One price): ${uss.length}`)
  console.log(`  left out as commercial: ${skipped.length}`)
  console.log(`  not found on TC-web:    ${missing.length}`)
  console.log(`  TC-web models:          ${rows.length}  (${add.length} new, ${rows.length - add.length} already a target)`)
  if (catalog._makers) console.log('\nMakes TC-web has: ' + catalog._makers.join(', '))
  if (missing.length) console.log('\nNot found on TC-web:\n  ' + [...new Set(missing)].join('\n  '))
  console.log('\nplan: out/tcweb-targets-plan.csv')
  if (!WRITE) { console.log('\nDRY RUN: nothing written. Add --write to save the new targets.'); return }
  const clean = add.map(({ _from, _tc, ...r }) => r)
  for (let i = 0; i < clean.length; i += 200) {
    const { error } = await supabase.from('scrape_targets').upsert(clean.slice(i, i + 200), { onConflict: 'source,lot_type,maker_code,car_code', ignoreDuplicates: true })
    if (error) { console.log('Error: ' + error.message + (/scrape_targets_source_check/.test(error.message) ? '  -> run migration 162 first' : '')); process.exit(1) }
  }
  console.log(`\n${clean.length} TC-web target(s) added.`)
}
main().then(() => setTimeout(() => process.exit(0), 200)).catch((e) => { console.log(e.message); process.exit(1) })
