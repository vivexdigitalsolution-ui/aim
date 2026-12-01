'use strict'

/**
 * extras.js — for open cars that were ALREADY read: gets the two newer things without reading the whole sheet again.
 *   1. the sheet's Japanese maker, model and grade (with English), for cars that have no docket;
 *   2. the seat colour of USS leather cars: what the sheet writes, else from the cabin photo (etc_01). ASNET: only what the sheet writes.
 * Cars not read yet get both from the normal reading (enrich.js). One small Claude request a car.
 *
 *   node extras.js               only counts the cars and the estimated cost: NO Claude request
 *   node extras.js --limit 20    read 20 of them (bidding cars with the nearest deadline first)
 *   --source uss|asnet           only that source
 *   --parallel 1..12             cars at the same time (default 6)
 */

require('dotenv').config()
const supabase = require('./lib/db')
const { withPaid } = require('./lib/paid')
const claude = require('./lib/claude')
const { loadRef } = require('./lib/ref')
const { READ_SCHEMA } = require('./lib/enrich')
const { headerZoom } = require('./lib/sheetzoom')
const { runPool, patiently } = require('./lib/parallel')
const { refreshBatchCopies } = require('./lib/batchcopy')
const { mergeModelCode } = require('./lib/modelcode')

const arg = (n) => { const i = process.argv.indexOf(n); return i > -1 ? process.argv[i + 1] : null }
const LIMIT = parseInt(arg('--limit') || '0', 10) || 0
const SOURCE = (arg('--source') || '').toLowerCase()
const PARALLEL = Math.min(12, Math.max(1, parseInt(arg('--parallel') || '6', 10) || 6))
const PER_CAR = [0.0003, 0.0007]      // US$, an estimate until a first run has been measured

const FIELDS = ['sheet_maker_ja', 'sheet_maker_en', 'sheet_model_ja', 'sheet_model_en', 'sheet_grade_ja', 'sheet_grade_en', 'model_code', 'seat_photo_colours', 'sheet_seat_colours']
const SCHEMA = { type: 'object', additionalProperties: false, required: FIELDS, properties: Object.fromEntries(FIELDS.map((f) => [f, READ_SCHEMA.properties[f]])) }
const SYSTEM = `You read parts of one used Japanese car's auction sheet and, when given, a photo of its front cabin.
Rules:
- Copy the Japanese maker, model name and grade exactly as printed, and give each in English. Add nothing that is not printed. "" for what is not printed, not shown in the pictures or unreadable. model_code is the full code printed in the 型式 box, or null.
- SEAT PHOTO: only when one is given. Give the colour(s) of the SEATS only: not the dashboard, doors, carpet or steering wheel, and not a plastic or paper cover, a person's clothes, a shadow or glare. Seats of one colour: one item. Seats made in two clearly different colours (two tone): two items, the larger area first; stitching or piping alone is not a second colour. Answer only when a good part of a seat's own surface (cushion or backrest) is clearly visible. When only a corner or edge of a seat shows, or it is covered, in shadow, in glare, or you are not sure of the colour: []. A wrong colour is worse than none. Never take the colour from the armrest, centre console, dashboard or door trim, or from coloured light. Without a SEAT PHOTO: [].
- sheet_seat_colours: only an interior or seat colour WRITTEN on the sheet (内装色 box, or words such as 黒革 or 赤×黒レザー; written words naming two colours come before a box naming one; never the outside colour). [] when none is written or that part of the sheet is not shown.`

const cabin = (photos) => (Array.isArray(photos) ? photos.find((u) => /\/etc_01\.\w+$/i.test(u)) || null : null)

async function pages(build) {
  const out = []
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().order('id').range(from, from + 999)
    if (error) throw error
    out.push(...data)
    if (data.length < 1000) return out
  }
}

/** The open, already read cars that miss one of the two. */
async function todo(C) {
  const cols = 'id,brand,model,model_code,chassis_no,equipment,photos,sheet_url,sheet_info,interior_color'
  const bid = SOURCE === 'asnet' ? [] : await pages(() => supabase.from('lots').select(cols + ',lot_no,bid_deadline').eq('my_eligible', true).gt('bid_deadline', new Date().toISOString()).not('enriched_at', 'is', null))
  const priced = new Set()
  for (let from = 0; bid.length; from += 1000) {
    const { data, error } = await supabase.from('lot_costs').select('lot_id').order('lot_id').range(from, from + 999)
    if (error) throw error
    data.forEach((r) => priced.add(r.lot_id))
    if (data.length < 1000) break
  }
  const now = new Date().toISOString()
  const one = await pages(() => {
    let q = supabase.from('one_price_lots').select(cols + ',source,docket_id,features,deadline').or(`deadline.gt."${now}",and(source.eq.asnet,deadline.is.null)`).not('enriched_at', 'is', null)
    if (SOURCE) q = q.eq('source', SOURCE)
    return q
  })
  const rows = [
    ...(await withPaid(supabase, 'lots', bid)).sort((a, b) => String(a.bid_deadline).localeCompare(String(b.bid_deadline))).map((c) => ({ ...c, table: 'lots', source: 'uss', docket: priced.has(c.id) })),
    ...(await withPaid(supabase, 'one_price_lots', one)).map((c) => ({ ...c, table: 'one_price_lots', source: c.source || 'uss', docket: !!c.docket_id })),
  ]
  return rows.map((c) => ({
    ...c,
    needNames: !c.sheet_info && !c.docket && !!c.sheet_url,
    needSeats: c.source !== 'asnet' && !c.interior_color && C.pageEquipment(c.equipment).leather && !!(cabin(c.photos) || c.sheet_url),
  })).filter((c) => c.needNames || c.needSeats)
}

async function readOne(car, C) {
  const content = [], pictures = []
  const add = (block, what) => { content.push(block); pictures.push(what) }
  // the colour may be written anywhere on the sheet, and ASNET sheets all differ: then the whole sheet is sent
  if (car.sheet_url && (car.needSeats || (car.needNames && car.source === 'asnet'))) add(claude.imageBlock(car.sheet_url), 'the auction sheet')
  if (car.needNames) {
    const big = await headerZoom(car.sheet_url, car.source)
    if (big && (car.source !== 'asnet' || big.what.startsWith('ENLARGED COPY'))) add(big.block, big.what)
    else if (!pictures.length) add(claude.imageBlock(car.sheet_url), 'the auction sheet')
  }
  if (car.needSeats && cabin(car.photos)) add(claude.imageBlock(cabin(car.photos)), 'SEAT PHOTO (the front cabin)')
  content.push({ type: 'text', text: 'Pictures in order: ' + pictures.map((p, i) => i + 1 + ' = ' + p).join('; ') + `\nListing: ${car.brand} ${car.model}` })
  const { data: read } = await claude.ask({ system: SYSTEM, content, schema: SCHEMA, effort: 'low', maxTokens: 4000 })

  const patch = {}
  if (car.needNames) {
    const word = (v) => String(v || '').trim().slice(0, 200)
    const pair = (ja, en) => (word(ja) ? { ja: word(ja), en: C.plainText(word(en)) } : null)
    // saved even when nothing could be read, so the car is not asked about again
    const code = mergeModelCode(car.model_code, read.model_code, car.chassis_no).code
    if (code && code !== car.model_code) patch.model_code = code
    patch.sheet_info = { maker: pair(read.sheet_maker_ja, read.sheet_maker_en), model: pair(read.sheet_model_ja, read.sheet_model_en), grade: pair(read.sheet_grade_ja, read.sheet_grade_en), model_code: code }
  }
  const written = car.needSeats || car.source === 'asnet' ? C.interiorColour(read.sheet_seat_colours) : null
  const interior = written || (car.needSeats && cabin(car.photos) ? C.interiorColour(read.seat_photo_colours) : null)
  if (car.needSeats || interior) patch.interior_color = interior ? interior.value : 'Unknown'
  if (interior && car.table === 'one_price_lots') patch.features = [...(car.features || []).filter((f) => !String(f.key).startsWith('int_')), interior.feature]
  const up = await supabase.from(car.table).update(patch).eq('id', car.id)
  if (up.error) throw new Error(up.error.message)
  if (car.table === 'lots') {
    if (interior) {
      const f = interior.feature
      const del = await supabase.from('lot_features').delete().eq('lot_id', car.id).like('key', 'int\\_%')
      if (del.error) throw new Error(del.error.message)
      const ins = await supabase.from('lot_features').insert({ lot_id: car.id, key: f.key, label: f.label, grp: f.group, source: f.source, evidence: f.evidence })
      if (ins.error) throw new Error(ins.error.message)
    }
    await refreshBatchCopies(car.id)
  }
  return { names: patch.sheet_info, colour: patch.interior_color }
}

async function main() {
  if (SOURCE && !['uss', 'asnet'].includes(SOURCE)) { console.log('--source needs uss or asnet'); process.exit(1) }
  const ref = await loadRef(), C = ref.duty
  if (!ref.hasSheetInfo) { console.log('Run supabase/migrations/68_sheet_names_interior.sql in the Supabase SQL editor first.'); process.exit(1) }
  const all = await todo(C)
  const usd = (n) => 'US$' + (n * PER_CAR[0]).toFixed(2) + ' to ' + (n * PER_CAR[1]).toFixed(2)
  console.log(`${all.length} open, already read car(s) miss something: ${all.filter((c) => c.needSeats).length} need the seat colour, ${all.filter((c) => c.needNames).length} need the Japanese names (no docket). Estimated cost for all: ${usd(all.length)}.`)
  if (!LIMIT) { console.log('Nothing was sent to Claude. To read some: node extras.js --limit 20'); return }
  if (!claude.isReady()) { console.log('ANTHROPIC_API_KEY is empty in scraper/.env: nothing done.'); process.exit(1) }
  const rows = all.slice(0, LIMIT)
  console.log(`Reading ${rows.length} (estimated ${usd(rows.length)}) ...`)
  let done = 0, failed = 0, stop = false
  await runPool(rows, async (car) => {
    try {
      const r = await patiently(() => readOne(car, C), { stopped: () => stop })
      console.log(`[${++done + failed}/${rows.length}] ${car.brand} ${car.model} ${car.lot_no || ''}:${r.colour ? ' seats ' + r.colour : ''}${r.names?.grade ? ' | grade ' + r.names.grade.ja + ' = ' + r.names.grade.en : ''}`)
      return {}
    } catch (e) {
      if (/token cap|not set up|credit balance is too low/i.test(e.message)) { if (!stop) console.log('STOPPED: Claude cannot be used now. ' + e.message); stop = true; process.exitCode = 1; return {} }
      console.log(`[${done + ++failed}/${rows.length}] ${car.brand} ${car.model} ${car.lot_no || ''}: FAILED ${e.message}`)
      return {}
    }
  }, { parallel: PARALLEL, stopped: () => stop })
  console.log(`\nDone ${done}, failed ${failed}. ${claude.summary()}`)
}

main().catch((e) => { console.error(e); process.exit(1) })
