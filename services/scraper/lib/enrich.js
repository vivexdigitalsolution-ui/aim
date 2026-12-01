'use strict'

/**
 * lib/enrich.js — fills in what the listing page does not give, for ONE lot, using only that lot's own data:
 *   1. Claude reads the auction sheet picture (+ the scraped text) -> chassis code, first register month, inspection date,
 *      doors, seats, drive, English inspection note, a short selling-points text, and a 0-10 "how much to sell" score + accident flag.
 *   2. Finds the Customs docket with the STRICT free rule (duty.ts guessDocket): chassis code + engine + trim name must all match.
 *      Otherwise "no docket" and no duty. No estimate from a near docket, no AI pick, no remembered guess.
 *   3. Works the duty out (now, and once the car has aged into the next band). Plain maths, no AI.
 * Pure function: no database, the caller passes the reference data and the `ask` function (so it is testable offline).
 * `zoom` (lib/sheetzoom headerZoom), when given, adds an enlarged copy of the sheet's header.
 */

const { mergeModelCode } = require('./modelcode')

const nullable = (type, extra = {}) => ({ anyOf: [{ type }, { type: 'null' }], ...extra })
// the same list as core SEAT_COLOURS (features.ts)
const SEAT_COLOURS = ['Black', 'Grey', 'White', 'Beige', 'Brown', 'Red', 'Blue', 'Orange', 'Yellow', 'Green']

const READ_SCHEMA = {
  type: 'object', additionalProperties: false,
  required: ['written_lines', 'sheet_maker_ja', 'sheet_maker_en', 'sheet_model_ja', 'sheet_model_en', 'sheet_grade_ja', 'sheet_grade_en', 'seat_photo_colours', 'sheet_seat_colours', 'model_code', 'fuel', 'steering', 'chassis_no', 'first_reg_year', 'first_reg_month', 'inspection_until', 'doors', 'seats', 'drive', 'inspector_note_en', 'selling_points', 'highlight_score', 'highlight_reason', 'accident', 'doubts', 'handwriting', 'uncertain'],
  properties: {
    written_lines: { type: 'array', items: { type: 'string' }, description: 'copy, word for word as printed and one item per line, ALL the text written for this car in the selling points box (セールスポイント), the notes boxes (注意事項, 特記事項) and the grade box. Japanese stays Japanese: no translating, shortening or leaving words out. Not the equipment checkbox block, not the damage diagram, not the form\'s own printed labels. Empty when nothing is written' },
    sheet_maker_ja: { type: 'string', description: 'the maker exactly as printed on the sheet, in Japanese (usually the first line of the 車名 box, or the メーカー box), e.g. トヨタ; "" when the sheet does not print it' },
    sheet_maker_en: { type: 'string', description: 'that maker in English, e.g. Toyota; "" when sheet_maker_ja is ""' },
    sheet_model_ja: { type: 'string', description: 'the model name exactly as printed in the 車名 box, without the maker, e.g. ランドクルーザー250; "" when not printed or unreadable' },
    sheet_model_en: { type: 'string', description: 'that model name in English as the maker writes it, e.g. Land Cruiser 250; "" when sheet_model_ja is ""' },
    sheet_grade_ja: { type: 'string', description: 'the whole text of the グレード box exactly as printed (all its lines joined), e.g. ハイブリッドW×B; "" when empty or unreadable' },
    sheet_grade_en: { type: 'string', description: 'that grade text in English, every word of it, nothing added and nothing left out, e.g. Hybrid WxB; "" when sheet_grade_ja is ""' },
    seat_photo_colours: { type: 'array', items: { type: 'string', enum: SEAT_COLOURS }, description: 'only when a SEAT PHOTO is given, otherwise []. See the SEAT PHOTO rule' },
    sheet_seat_colours: { type: 'array', items: { type: 'string', enum: SEAT_COLOURS }, description: 'the interior or seat colour WRITTEN on the sheet: the 内装色 box (ブラウン系 = Brown) or written words such as 黒革 (Black) or 赤×黒レザー (Red and Black: two items). Written words naming two colours come before a box naming one. Never the outside colour (外装色, 外色, 元色); [] when no interior colour is written' },
    model_code: nullable('string', { description: 'the whole code in the sheet\'s 型式 box WITH its front part, e.g. 3BA-AGH40W' }),
    fuel: { anyOf: [{ type: 'string', enum: ['Petrol', 'Diesel', 'Hybrid', 'Plug-in hybrid', 'Electric'] }, { type: 'null' }], description: 'fuel type: the 燃料 box on the sheet (ガソリン = Petrol, 軽油 = Diesel) and the model name (HYBRID, e:HEV, PHEV, EV); a hybrid is shown as ガソリン on the sheet, so use the name; null when not clear' },
    steering: { anyOf: [{ type: 'string', enum: ['LHD', 'RHD'] }, { type: 'null' }], description: 'steering side, mainly from the sheet\'s ハンドル box: 左 = LHD, 右 = RHD; where both 左 and 右 are printed, the circled or marked one. Also 左ハンドル, 左H or LHD / 右ハンドル or RHD written anywhere for this car; null when the box is empty or unmarked and nothing else says' },
    chassis_no: nullable('string', { description: 'the chassis / body number in the 車台No. box, e.g. ZWR90-0030775 (series code, hyphen, serial number); null when the box is empty or unreadable' }),
    first_reg_year: nullable('integer', { description: 'year of first registration (初度登録), Gregorian' }),
    first_reg_month: nullable('integer', { description: 'month of first registration, 1-12' }),
    inspection_until: nullable('string', { description: 'vehicle inspection (車検) expiry as YYYY-MM, or null when none / not shown' }),
    doors: nullable('integer'),
    seats: nullable('integer'),
    drive: { anyOf: [{ type: 'string', enum: ['2WD', '4WD'] }, { type: 'null' }] },
    inspector_note_en: nullable('string', { description: 'the inspection note: scratches, dents, repairs, interior condition from the sheet, translated to English, short; null when none' }),
    selling_points: nullable('string', { description: 'at most 3 short lines (separated by newline) a Malaysian buyer cares about: fitted parts written on the sheet, high spec equipment, low mileage for the year, one owner, no accident ...; only facts from the sheet or the listing' }),
    highlight_score: { type: 'integer', description: '0-10: how much there is to sell. 0 = plain car; 5 = clean with some good equipment; 8-10 = many fitted parts or very high spec, low mileage for its age, no accident, clean body' },
    highlight_reason: nullable('string', { description: 'one short line (max 12 words) why this score' }),
    accident: { anyOf: [{ type: 'boolean' }, { type: 'null' }], description: 'true when the sheet shows repair history / accident (修復歴, R, RA) or heavy body damage; false when clearly none; null when unreadable' },
    doubts: { type: 'array', items: { type: 'string' }, description: 'anything unreadable or that disagrees with the listing' },
    handwriting: { type: 'boolean', description: 'true when any value that matters (first registration date, chassis number, mileage, model code, grade, accident / repair mark, the inspector note) is HANDWRITTEN on the sheet or in a handwritten correction; false when the sheet is printed' },
    uncertain: { type: 'array', items: { type: 'string' }, description: 'the fields you are NOT confident about, each as "field: why", e.g. "first registration: handwritten, 4 or 9?", "chassis number: smudged". Empty when you are confident in everything you filled in' },
  },
}

const FEATURE_RULE = `
- BASIC EQUIPMENT is taken from the listing, not from your reading. Ignore the pre-printed equipment checkbox block completely (装備, 装備品, 純正装備品, 純正品: a grid such as PS PW AW SR サンルーフ 革シート ナビ TV エアB ABS キーレス), whether a name in it is circled or not: never use it for features, selling_points or any note. Never list as a feature: air conditioning, power steering, power windows, plain alloy wheels, plain navigation or TV, airbags, ABS, keyless entry.
- written_lines is the most important answer: a program finds the car's features in it, so a word left out or miscopied is a feature lost. Copy EVERY line written for this car in セールスポイント, 注意事項, 特記事項, other free notes and the grade box, complete and character for character, however small the print.
- features: the program already finds everything in the KNOWN list below from written_lines. Do NOT list those again. List only the other extra features and added equipment written for this car (a part, brand, package or option that is not in the KNOWN list), one by one; [] when there is none. The evidence is only the words that name that one feature, not the whole line. Only what is written, never what the model usually has, and never from how the car looks in a photo. evidence is required and must be the exact printed words (never a description of a circle or mark), and the name must be the same thing those words name (a brand name alone does not say what the part is). Do not say whether a part is original or aftermarket. Never write that something is not marked or not fitted.
- GOO SHEETS (グー鑑定: a blue-framed condition check sheet fills the right side): the narrow LEFT column has, from top to bottom, the 装備 checkbox grid (ignore it) and then, under its own heading セールスポイント, a dense block of small text with many items separated by slashes. That block is written for this car and is NOT the checkbox block: it usually names many features. Always look there, copy all of it into written_lines and list its features. The condition notes inside the blue frame are damage remarks, not features.`

/** Safety net for the "sheet is the truth" rule: when Claude itself says a value was assumed, guessed or blank, the value is not used (null), whatever it filled in. */
const GUESS = /assum|guess|infer|probabl|likely|blank|not printed|not shown|not visible|missing|no month|estimat/i
// (the first-registration month is NOT in this list: a best-guess month from 1 to 12 is allowed and used, the car is still flagged for a check)
const GUESS_FIELDS = [[/chassis/i, ['chassis_no']], [/model.?code|型式/i, ['model_code']], [/inspection|車検/i, ['inspection_until']]]
// the steering box left empty stays empty: a side Claude's own notes call unclear or unmarked is not used (a Japanese car with an empty
// box was answered "RHD" with such a note, 1 Dec 2026)
const STEERING_DOUBT = /empty|blank|unclear|not (clearly|marked|circled|printed|shown|visible|confirmed|written|stated)|verify|assum|guess|infer|probabl|likely|\?/i
function dropGuesses(read, listingCode = null) {
  if (read.steering && [...(read.uncertain || []), ...(read.doubts || [])].some((u) => /steering|ハンドル/i.test(u) && String(u).split(/;/).some((part) => /steering|ハンドル/i.test(part) && STEERING_DOUBT.test(part)))) read.steering = null
  for (const u of [...(read.uncertain || []), ...(read.doubts || [])].map((x) => String(x))) {
    if (!GUESS.test(u)) continue
    for (const [re, fields] of GUESS_FIELDS) if (re.test(u) && !(listingCode && fields.includes('model_code'))) fields.forEach((f) => { if (read[f] != null) { read[f] = null } })
  }
}

const READ_SYSTEM = `You read one used Japanese auction car for a Malaysian importer. You get the auction sheet image(s) and the scraped listing text.
THE SHEET IS THE ONLY TRUTH. A value counts only when it is printed or written on the sheet (or in the scraped text). If a box is blank, not printed, cut off or cannot be read, the value is null (false or an empty list for flags). Never guess, assume, infer, estimate or fill in a value from what the model usually has, from the listing year, from a slash or a pattern, or from anything not shown. Put a blank field in uncertain.
Rules:
- Only give a value you can read on the sheet or that is certain; otherwise null. Never guess a chassis code or a date. The ONE exception is the first-registration MONTH: see the rule below, a best guess is wanted there.
- model_code is read from the 型式 box of the SHEET, with its front part (3BA-AGH40W), not the chassis number. The front part before the hyphen (3BA, 6AA, 5BA ...) is the part that matters most: read it carefully; where the sheet prints it in its own cell, join it with a hyphen. When it is handwritten or unclear, still give your best reading of it and say so in uncertain. The listing's code usually has only the back part: use it to check your reading of the back, but never copy it in place of reading the box, and never add a front part the sheet does not show (then give only what is printed).
- fuel: Petrol, Diesel, Hybrid (also e:HEV and mild hybrid), Plug-in hybrid or Electric. The 燃料 box says ガソリン (petrol) or 軽油 (diesel); a hybrid is printed as ガソリン, so a HYBRID / e:HEV / HEV word in the model name or on the sheet means Hybrid. null when not clear.
- STEERING: look for the box headed ハンドル on the sheet (on many sheets in the 輸入車 area, beside 輸入区分). A lone 左 in it means left-hand drive (LHD); a lone 右 means right-hand drive (RHD). Where the sheet prints both (左・右), only the circled or marked one counts. 左 and 右 look alike: look closely at the lower part (工 in 左, a square 口 in 右). 左ハンドル, 左H or LHD written for this car also mean LHD. When the box is empty or neither is marked, and nothing else says: null. Never guess from the brand, the model or the photo.
- chassis_no is the number printed in the 車台No. box (bottom right, above シリアルNo.), for example ZWR90-0030775 or AAHH45-0069995. Copy it exactly, letters and digits as printed; do not confuse it with the model code in the 型式 box, and null when the box is empty.
- First registration is the month and year of first registration on the sheet (the Japanese era year must be converted: Reiwa 4 = 2022, Reiwa 5 = 2023, Heisei 30 = 2018). If the month number is hard to read, give your BEST GUESS of it (a whole number from 1 to 12) in first_reg_month and add "first registration month: best guess" to uncertain; the sheet is flagged for a check but the guess is used. Only when there is no mark at all in the month space (nothing written or printed before 月) is first_reg_month null. The year must still be read from the sheet.
- HOW THE FIRST-REGISTRATION BOX IS WRITTEN (初度登録年月, top left of the sheet, under the 車歴 / 排気量 row, left of the 車名 box): era letter and year, then a slash, then the month number, then the character 月. Example "R7 / 10月" = Reiwa 7 = 2025, month 10 = October. The era letter is R (Reiwa: R1 = 2019 ... R7 = 2025, R8 = 2026), H (Heisei: H30 = 2018) or S (Showa). The month is ALWAYS a whole number from 1 to 12 written just before 月: read both digits ("10", "11", "12" have two digits; a lone "1" before 月 is January). A number you read as 0 or above 12 means you misread it: look again. The slash and the month are often handwritten, sometimes in a small space or tilted: that is normal. If you can read a month number, fill first_reg_month with it and list "first registration month: handwritten" in uncertain. If the digits are unclear, pick the most likely whole number from 1 to 12 and list "first registration month: best guess"; a guess is better than null. Use null only when the space before 月 has no mark at all. The 車検 box (inspection expiry, "R 9 年 10 月" style) uses the same era-year-month writing but is a different date: do not take the month from it.
- ENLARGED HEADER: when one is given, it is the top of the same sheet made bigger. Read the first registration year and month, the model code, the car name and the grade from it, where the print is clearest. Where a line is cut off at its edge, take the whole text from the full sheet.
- Check the month before answering: it is the number written directly before 月 in the first registration box. The number after R, H or 令和 is the YEAR, never the month ("令和6 / 2月" is month 2, "R8 / 10月" is month 10). Do not take the month from the 車検 box or from an auction date or sheet number.
- ENLARGED COPY: when one is given (the sheet picture is small), it is the whole sheet made bigger: read everything from it, the chassis number and the written lines above all.
- SEAT PHOTO: when one is given, it shows the front cabin of this car and is used for ONE thing only, seat_photo_colours; never list a feature or note from it. Give the colour(s) of the SEATS only: not the dashboard, doors, carpet or steering wheel, and not a plastic or paper cover, a person's clothes, a shadow or glare. Seats of one colour: one item. Seats made in two clearly different colours (two tone): two items, the larger area first; stitching or piping alone is not a second colour. Answer only when a good part of a seat's own surface (cushion or backrest) is clearly visible. When only a corner or edge of a seat shows, or it is covered, in shadow, in glare, or you are not sure of the colour: []. A wrong colour is worse than none. Never take the colour from the armrest, centre console, dashboard or door trim, or from coloured light.
- drive: 4WD when the sheet or model shows 4WD / AWD, otherwise 2WD; null when unknown.
- Write English only. Keep the notes short and factual; do not add opinions. In every field, never use the word aftermarket and never say whether a part is original, genuine or not: only what the car has. Do not mention any company, auction house or website name.
- selling_points: facts only, max 3 lines. Lead with what makes the car easy to sell: fitted parts, high spec, low mileage for its age, no accident, only light scratches.
- highlight_score is your honest 0-10 rating of that (a plain car is 0-3). accident is true only for repair history or heavy damage.
- doubts: short notes for staff (unreadable sheet, value that disagrees with the listing). Empty array when clear.
- handwriting: true when something that matters is handwritten (a handwritten first-registration date, chassis number, mileage, grade, repair mark or note). Handwriting is the main reason a value is wrong, so be strict.
- uncertain: list every value you filled in but are not sure of (handwritten, smudged, tiny, cut off, or two readings possible) as "field: why". If you are only guessing, leave the value null instead and say why in doubts. Empty array when you are sure of everything.` + FEATURE_RULE

/** The instructions with the list of features the program finds by itself (the same for every car, so they are cached). */
function readSystem(D) {
  const known = (D.CATALOG || []).filter((d) => d.group !== 'Interior colour').map((d) => d.label)
  return READ_SYSTEM + (known.length ? '\nKNOWN list (the program finds these itself): ' + known.join('; ') + '.' : '')
}

function lotText(lot) {
  const bits = [
    `Brand: ${lot.brand}`, `Model: ${lot.model}`, lot.model_code && `Model code (listing): ${lot.model_code}`, lot.grade && `Grade: ${lot.grade}${lot.interior_grade ? ' / interior ' + lot.interior_grade : ''}`,
    lot.mfg_year && `Year (listing): ${lot.mfg_year}${lot.mfg_month ? '/' + lot.mfg_month : ''}`, lot.mileage_km != null && `Mileage: ${lot.mileage_km} km`, lot.engine_cc && `Engine: ${lot.engine_cc} cc`,
    lot.transmission && `Transmission: ${lot.transmission}`, lot.drive && `Drive (listing): ${lot.drive}`, lot.fuel && `Fuel: ${lot.fuel}`,
    lot.equipment && `Equipment (listing): ${lot.equipment}`, lot.notes && `Seller notes (listing): ${lot.notes}`, lot.inspector_report && `Inspector (listing): ${lot.inspector_report}`,
  ]
  return bits.filter(Boolean).join('\n')
}

/**
 * The docket + duty step, on its own (no AI): used by enrichLot and by reprice.js.
 * Strict rule: chassis code + engine + trim name must all match one docket (JPY dockets only); otherwise "no docket" (no estimate, no AI pick).
 * A docket chosen by staff for this model (forceDocket) is used as it is.
 * @returns {{ cost: object|null, notes: string[], docketSource: string|null, docket: object|null }}
 */
function priceLot({ lot, code, regYear, regMonth, ref, today = new Date(), forceDocket = null, decision = null }) {
  const D = ref.duty
  const notes = []
  // v2: a decision (core decideDocket) already chose: only confirmed / trusted carry a docket; review / none carry none
  const g = decision ? { docket: decision.docket, reason: decision.reason } : forceDocket ? { docket: forceDocket } : D.guessDocket(ref.dockets, { brand: lot.brand, model: lot.model, model_code: code, engine_cc: lot.engine_cc, transmission: lot.transmission, seats: lot.seats, family: ref.families?.get(lot.maker_code + '|' + lot.car_code) || null, sheet_text: [lot.sales_points, lot.notes, lot.notes_en, lot.inspector_report, lot.inspector_report_en, lot.equipment].filter(Boolean).join(' ') })
  const docket = g.docket
  const source = docket ? (decision ? decision.status : forceDocket ? 'chosen' : 'code') : null
  if (!docket) notes.push(decision?.status === 'review' ? `docket check needed: ${g.reason}` : `no docket: ${g.reason}`)
  let cost = null
  // month not readable: when every month of the year gives the same docket column the duty is still exact (see dutyMonth)
  const month = docket ? D.dutyMonth(regYear, regMonth, today) : regMonth
  if (docket && regYear && month) {
    const cur = docket.currency_code
    const rate = ref.fx?.[cur]?.rate
    const info = (ref.currencies || []).find((c) => c.code === cur)
    if (!(rate > 0)) notes.push(`no exchange rate for ${cur}`)
    else {
      const input = { docket, mfgYear: regYear, mfgMonth: month, rate, rates: ref.rates, standardFare: info?.standard_fare_myr ?? undefined, vehicleType: lot.vehicle_type === 'non_car' ? 'non_car' : 'car', today }
      const now = D.calcDuty(input)
      const from = D.matangFrom(regYear, month, today)
      const later = D.calcDutyAt(input, from)
      cost = {
        docket_id: docket.id, age_months: now.ageMonths, duty_myr: now.dutyMyr,
        duty_after_matang_myr: !regMonth ? null : later.dutyMyr != null && later.band !== now.band ? later.dutyMyr : null,
        matang_from: `${from.year}-${String(from.month).padStart(2, '0')}-01`,
      }
      if (!regMonth) notes.push('first register month not readable: every month of ' + regYear + ' gives the same docket column, so the duty is exact')
      if (now.under12) notes.push('car is under 12 months old: 12-24 month docket figure used')
      now.warnings.forEach((w) => notes.push(w))
    }
  } else if (docket) notes.push('first register year / month not found: duty not calculated')
  return { cost, notes, docketSource: source, docket }
}

/**
 * @param {object} p
 * @param {object} p.lot            a row of public.lots
 * @param {object} p.ref            { duty (the duty.ts module), dockets, rates, currencies, fx: {JPY:{rate}} }
 * @param {object|null} p.forceDocket  a docket row chosen by staff (skips the matching rule)
 * @param {Function} p.ask          lib/claude.ask (or a fake)
 * @param {Function} p.imageBlock   lib/claude.imageBlock
 * @returns {{ patch: object, cost: object|null, mapEntry: object|null, notes: string[] }}
 */
async function enrichLot({ lot, ref, ask, imageBlock, zoom = null, today = new Date(), forceDocket = null }) {
  const D = ref.duty
  const notes = []
  const patch = {}

  // ── 1. read the sheet ──
  const photos = Array.isArray(lot.photos) ? lot.photos : []
  const content = [], pictures = []
  const add = (block, what) => { content.push(block); pictures.push(what) }
  if (lot.sheet_url) {
    add(imageBlock(lot.sheet_url), 'the auction sheet')
    const big = zoom ? await zoom(lot.sheet_url, lot.source) : null
    if (big) add(big.block, big.what)
  }
  // a USS leather car also gets its cabin photo (the third one, "etc_01"), for the seat colour when the sheet writes none. ASNET photos come
  // in no fixed order: not used. The cabin photo takes the place of the outside photo, so it costs nothing extra.
  const ussLeather = lot.source !== 'asnet' && !!D.pageEquipment?.(lot.equipment).leather
  const usedSeatPhoto = ussLeather ? photos.find((u) => /\/etc_01\.\w+$/i.test(u)) || null : null
  if (usedSeatPhoto) add(imageBlock(usedSeatPhoto), 'SEAT PHOTO (the front cabin)')
  else photos.slice(0, 1).forEach((u) => add(imageBlock(u), 'a photo of the car'))
  content.push({ type: 'text', text: (pictures.length ? 'Pictures in order: ' + pictures.map((p, i) => i + 1 + ' = ' + p).join('; ') + '\n' : '') + lotText(lot) })
  // v2: the sheet read also lists the car's features (core FEATURE_SCHEMA), so every feature is searchable
  const others = D.FEATURE_SCHEMA && { ...D.FEATURE_SCHEMA.properties.features, description: 'only the written extra features that are NOT in the KNOWN list; [] when there is none' }
  const schema = others ? { ...READ_SCHEMA, required: [...READ_SCHEMA.required, 'features'], properties: { ...READ_SCHEMA.properties, features: others } } : READ_SCHEMA
  // effort low (1 Dec 2026): high cost about 3 times as much with no clear gain over 995 cars each. What low missed is now covered in other
  // ways: the code finds the written features itself, and the sheet's header is sent enlarged for the month.
  const read = (await ask({ system: readSystem(D), content, schema, effort: 'low', maxTokens: 8000 })).data
  dropGuesses(read, lot.model_code)
  if (!lot.sheet_url) notes.push('no auction sheet picture')
  ;(read.doubts || []).forEach((d) => notes.push(d))

  // the full code: the front part from the sheet, the back part as the listing has it (lib/modelcode.js)
  const model = mergeModelCode(lot.model_code, read.model_code, read.chassis_no || lot.chassis_no)
  if (model.code && model.code !== lot.model_code) patch.model_code = model.code
  const code = patch.model_code || lot.model_code || null
  if (!lot.chassis_no && read.chassis_no) patch.chassis_no = String(read.chassis_no).trim().toUpperCase()
  const regYear = lot.mfg_year || read.first_reg_year || null
  const regMonth = lot.mfg_month || read.first_reg_month || null
  if (read.first_reg_month) patch.first_reg_month = read.first_reg_month
  if (!lot.mfg_month && read.first_reg_month) patch.mfg_month = read.first_reg_month
  if (!lot.mfg_year && read.first_reg_year) patch.mfg_year = read.first_reg_year
  if (read.inspection_until) patch.inspection_until = read.inspection_until
  if (read.doors) patch.doors = read.doors
  if (read.seats) patch.seats = read.seats
  if (!lot.drive && read.drive) patch.drive = read.drive
  if (!lot.fuel && read.fuel) patch.fuel = read.fuel
  if (ref.hasSteering && read.steering) patch.steering = read.steering      // the column comes with migration 17: before it exists nothing is written
  // the words are also taken out here, in case the model writes them anyway
  const plain = D.plainText || ((t) => t)
  if (read.selling_points) patch.sales_points = plain(read.selling_points)
  if (Number.isInteger(read.highlight_score)) patch.pick_score = Math.max(0, Math.min(10, read.highlight_score))
  if (read.highlight_reason) patch.pick_reason = plain(String(read.highlight_reason)).slice(0, 200)
  if (typeof read.accident === 'boolean') patch.accident = read.accident
  if (read.inspector_note_en) patch.inspector_report_en = plain(read.inspector_note_en)

  // the sheet's own Japanese maker, model, grade and code, with English beside them: for choosing a docket by hand
  const word = (v) => String(v || '').trim().slice(0, 200)
  const pair = (ja, en) => (word(ja) ? { ja: word(ja), en: plain(word(en)) } : null)
  const names = { maker: pair(read.sheet_maker_ja, read.sheet_maker_en), model: pair(read.sheet_model_ja, read.sheet_model_en), grade: pair(read.sheet_grade_ja, read.sheet_grade_en) }
  if (ref.hasSheetInfo && lot.sheet_url && (names.model || names.grade)) patch.sheet_info = { ...names, model_code: model.code }

  // interior colour: what the sheet writes comes first. Without it, a USS leather car is judged from its cabin photo ('Unknown' = looked at
  // and could not tell). ASNET: the sheet only. USS cars without leather in the listing get no colour.
  const written = D.interiorColour && (lot.source === 'asnet' || ussLeather) ? D.interiorColour(read.sheet_seat_colours) : null
  const interior = written || (usedSeatPhoto && D.interiorColour ? D.interiorColour(read.seat_photo_colours) : null)
  if (ref.hasSheetInfo && (usedSeatPhoto || interior)) patch.interior_color = interior ? interior.value : 'Unknown'

  // a car whose sheet is handwritten, or whose key values Claude is not sure of, is flagged: the car page warns buyers and staff to check the sheet
  const keyField = /first reg|registration|chassis|model code|mileage|accident|repair|grade|year/i
  const unsure = (read.uncertain || []).map((u) => String(u).trim()).filter(Boolean)
  const reasons = []
  if (read.handwriting) reasons.push('handwritten on the sheet')
  unsure.filter((u) => keyField.test(u)).forEach((u) => reasons.push(u))
  if (model.check) reasons.push(model.check)
  if (!lot.sheet_url) reasons.push('no auction sheet picture: read from the photo and listing only')
  patch.needs_review = reasons.length > 0
  patch.review_note = reasons.length ? ([...new Set(reasons)].join('; ')).slice(0, 300) : null

  // ── 2 + 3. docket and duty ──
  const lotNow = { ...lot, seats: patch.seats ?? lot.seats }
  // v2: the rule and Claude both pick and are compared (lib/lotdecision.js); a staff-chosen docket (forceDocket) still wins
  let decided = null, decision = null
  if (!forceDocket && D.decideDocket) {
    decided = await require('./lotdecision').decideLot({ lot: lotNow, code, ref, ask })
    decision = decided.decision
  }
  const priced = priceLot({ lot: lotNow, code, regYear, regMonth, ref, today, forceDocket, decision })
  notes.push(...priced.notes)
  const cost = priced.cost, mapEntry = null, source = priced.docketSource

  // features: Claude's list, plus what the free text matcher finds in the lot's own text that Claude did not list
  let features = []
  if (D.normalizeFeatures) {
    features = D.normalizeFeatures(read.features || [])
    const have = new Set(features.map((f) => f.key))
    // what the code finds in the copied written lines and the reading did not list
    if (D.writtenFeatures) D.writtenFeatures(read.written_lines).filter((f) => !have.has(f.key)).forEach((f) => { features.push(f); have.add(f.key) })
    // only the listing's own text (equipment codes, seller notes): never Claude's English summary, which can say more than the sheet does
    D.textFeatures(lot.equipment, lot.notes)
      .filter((k) => !have.has(k)).forEach((k) => features.push({ key: k, label: D.featureLabel(k), group: D.CATALOG.find((c) => c.key === k)?.group || 'Other', source: 'unknown', evidence: 'text match' }))
  }

  // a thing the sheet says is sent later ("スペアキー 後送") is not on the car
  if (D.dropSentLater) features = D.dropSentLater(features, read.written_lines)

  // sunroof and leather are what the listing's equipment says; the reading cannot add or keep one the listing does not list
  if (D.applyPageEquipment) {
    features = D.applyPageEquipment(features, lot.equipment)
    if (patch.sales_points) patch.sales_points = D.dropUnlisted(patch.sales_points, lot.equipment) || null
    if (patch.pick_reason && D.dropUnlisted(patch.pick_reason, lot.equipment) !== patch.pick_reason) patch.pick_reason = null
  }

  // the grown dictionary (null before database updates 69 and 70)
  let learned = []
  if (ref.dictionary && D.applyDictionary) {
    learned = D.learnWords(features, read.written_lines, ref.dictionary)
    const listed = features
    features = D.applyDictionary(features, read.written_lines, ref.dictionary)
    // a word staff switched off is not shown anywhere: not as a feature, and not in the short texts for buyers
    const hidden = listed.filter((f) => f.key.startsWith('x:') && !features.some((g) => g.key === f.key || D.wordKey(g.evidence) === D.wordKey(f.evidence))).map((f) => f.label)
    if (patch.sales_points) patch.sales_points = D.dropNamed(patch.sales_points, hidden) || null
    if (patch.pick_reason && D.dropNamed(patch.pick_reason, hidden) !== patch.pick_reason) patch.pick_reason = null
  }
  if (interior) features.push(interior.feature)

  return { patch, cost, mapEntry, notes, docketSource: source, decided, features, learned }
}

module.exports = { enrichLot, priceLot, READ_SCHEMA }
