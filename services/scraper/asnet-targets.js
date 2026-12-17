'use strict'

/**
 * asnet-targets.js — build the ASNET scrape targets (One price only) from the USS One price targets.
 *
 *   node asnet-targets.js            DRY RUN: shows what would be added, writes nothing (also writes out/asnet-targets-plan.csv)
 *   node asnet-targets.js --write    adds the missing ASNET targets (a target that already exists is left alone)
 *
 * For every USS One price target that is switched on, its model is looked for in the ASNET model list (table asnet_catalog, filled by
 * `node asnet.js --probe`). Years, scores, model codes and grades are copied from the USS target. Commercial vehicles (vans, trucks,
 * pick-ups, buses, kei work vehicles: lib/asnet/commercial.js) are left out. ASNET has no sold history, so no History target is made.
 */

const fs = require('fs')
const path = require('path')
const supabase = require('./lib/db')
const { nameKey, matchModels, onAsnet } = require('./lib/asnet/map')
const { isCommercial } = require('./lib/asnet/commercial')

const WRITE = process.argv.includes('--write')

async function readAll(query) {
  const out = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await query().range(from, from + 999)
    if (error) throw new Error(error.message)
    out.push(...data)
    if (data.length < 1000) return out
  }
}

/** one target out of several USS targets that land on the same ASNET model: the widest of each setting */
function merge(list) {
  const first = list[0]
  const some = (f) => list.some((t) => !t[f] || !t[f].length)
  const union = (f) => some(f) ? null : [...new Set(list.flatMap((t) => t[f]))]
  const years = list.map((t) => t.year_from).filter((y) => y != null)
  return {
    year_from: years.length < list.length ? null : Math.min(...years),
    year_to: list.some((t) => t.year_to == null) ? null : Math.max(...list.map((t) => t.year_to)),
    scores: union('scores'), model_codes: union('model_codes'), grades: union('grades'),
    from: first,
  }
}

async function main() {
  const uss = await readAll(() => supabase.from('scrape_targets').select('*').eq('source', 'uss').eq('lot_type', 'one_price').eq('enabled', true).order('id'))
  const catalog = await readAll(() => supabase.from('asnet_catalog').select('maker_code,maker,car_code,car').order('maker_code').order('car_code'))
  const have = await readAll(() => supabase.from('scrape_targets').select('maker_code,car_code').eq('source', 'asnet').eq('lot_type', 'one_price'))
  if (!catalog.length) { console.log('asnet_catalog is empty: run  node asnet.js --probe  first.'); process.exit(1) }

  const makers = new Map()      // nameKey(ASNET make) -> { code, name, cars:[{code,name}] }
  for (const c of catalog) {
    const k = nameKey(c.maker)
    const m = makers.get(k) || makers.set(k, { code: c.maker_code, name: c.maker, cars: [] }).get(k)
    m.cars.push({ code: c.car_code, name: c.car })
  }
  const exists = new Set(have.map((t) => t.maker_code + '|' + t.car_code))

  const skipped = [], missing = [], byAsnet = new Map()
  for (const t of uss) {
    const label = `${t.brand_name} ${t.model_name}`
    if (isCommercial(t.brand_name, t.model_name)) { skipped.push(label); continue }
    const at = onAsnet(t.brand_name, t.model_name)
    const mk = makers.get(nameKey(at.brand))
    if (!mk) { missing.push(label + '  (make not on ASNET)'); continue }
    const { keep } = matchModels(mk.name, [at.model], mk.cars)
    if (!keep.length) { missing.push(label); continue }
    for (const car of keep) {
      const key = mk.code + '|' + car.code
      const e = byAsnet.get(key) || byAsnet.set(key, { maker_code: mk.code, maker: mk.name, car_code: car.code, car: car.name, from: [] }).get(key)
      e.from.push(t)
    }
  }

  const rows = []
  for (const e of byAsnet.values()) {
    if (isCommercial(e.maker, e.car)) { skipped.push(`${e.maker} ${e.car}  (ASNET name)`); continue }
    const w = merge(e.from)
    rows.push({
      label: `${e.maker} / ${e.car} (one_price)`, lot_type: 'one_price', source: 'asnet', maker_code: e.maker_code, car_code: e.car_code,
      brand_name: e.maker, model_name: e.car, year_from: w.year_from, year_to: w.year_to, scores: w.scores, model_codes: w.model_codes, grades: w.grades, enabled: true,
      _from: e.from.map((t) => t.model_name).join(' + '),
    })
  }
  const add = rows.filter((r) => !exists.has(r.maker_code + '|' + r.car_code))

  fs.mkdirSync(path.join(__dirname, 'out'), { recursive: true })
  const csv = ['make,asnet_model,year_from,scores,model_codes,grades,from_uss_models,status']
  for (const r of rows) csv.push([r.brand_name, r.model_name, r.year_from ?? '', (r.scores || []).join(' '), (r.model_codes || []).join(' '), (r.grades || []).join(' '), r._from, exists.has(r.maker_code + '|' + r.car_code) ? 'already there' : 'new'].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(','))
  fs.writeFileSync(path.join(__dirname, 'out', 'asnet-targets-plan.csv'), csv.join('\n'))

  console.log(`USS One price targets on: ${uss.length}`)
  console.log(`  left out as commercial: ${skipped.length}`)
  console.log(`  not found on ASNET:     ${missing.length}`)
  console.log(`  ASNET models:           ${rows.length}  (${add.length} new, ${rows.length - add.length} already a target)`)
  if (skipped.length) console.log('\nCommercial (left out):\n  ' + skipped.join('\n  '))
  if (missing.length) console.log('\nNot found on ASNET:\n  ' + missing.join('\n  '))
  console.log('\nplan: out/asnet-targets-plan.csv')

  if (!WRITE) { console.log('\nDRY RUN: nothing written. Add --write to save the new targets.'); return }
  const clean = add.map(({ _from, ...r }) => r)
  for (let i = 0; i < clean.length; i += 200) {
    const { error } = await supabase.from('scrape_targets').upsert(clean.slice(i, i + 200), { onConflict: 'source,lot_type,maker_code,car_code', ignoreDuplicates: true })
    if (error) { console.log('Error: ' + error.message); process.exit(1) }
  }
  console.log(`\n${clean.length} ASNET target(s) added.`)
}

main().catch((e) => { console.log(e.message); process.exit(1) })
