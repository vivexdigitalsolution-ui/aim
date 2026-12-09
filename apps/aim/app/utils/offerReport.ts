// The offer report: 3 cars per A4-landscape page, grouped by category. Same layout as the Nexus recon offer report
// (copied here from the old auction project, unchanged; the two flags are embedded). Opens the browser print dialog; choose "Save as PDF".

export interface ReportCar {
  brand: string; model: string; code: string | null
  year: number | null; month: number | null; fuel: string | null; color: string | null
  mileage: number | null; engine_cc: number | null; transmission: string | null; drive: string | null
  grade: string | null; venue: string; lot_no: string; one_price?: boolean
  auction_date: string; deadline_time: string       // the bid deadline in Malaysia time: date 'YYYY-MM-DD', time 'HH:mm'
  doors: number | null; seats: number | null; inspection_until: string | null      // inspection_until 'YYYY-MM'
  // last column: history price in yen and how the import price is built
  history_price_jpy: number | null; history_note: string | null; rate: number           // rate = RM per 1 JPY
  body_myr: number | null; agent_jpy: number | null; agent_myr: number | null          // body price = history price; agent fee & shipping from the CIF rate table
  duty_myr: number | null; port_myr: number; inland_myr: number; ap_fee_myr: number
  import_myr: number | null                                                           // body + agent fee & shipping + duty + port + inland + AP fee
  sales_points: string | null; inspector_report: string | null
  category: string
  cover: string | null; interior: string | null; sheet: string | null
  more?: string[]                                   // the other photos (up to 4), in the narrow column next to the two big ones
  docket_name?: string | null; docket_jpy?: number | null; has_docket?: boolean      // shown under the car name (not on the customer copy)
  // deep search, internal copy only: the margin on top of the import price
  margin_pct?: number | null; margin_myr?: number | null; sell_myr?: number | null
}

/** 'offer' = the daily offer report; 'internal' = a deep-search option with the margin shown (staff only);
 *  'customer' = the same option for the customer: the caller has already put the margin INTO the body price, nothing about margin is printed. */
export type ReportView = 'offer' | 'internal' | 'customer'

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!))
const nl = (s: string | null, empty = '') => (s ? esc(s).replace(/\n/g, '<br>') : empty)
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const fmtDate = (s: string) => { const [y, m, d] = s.split('-').map(Number); return `${String(d).padStart(2, '0')} ${MONTHS[m - 1]} ${y}` }
// "4.5B" -> "Grade 4.5 / Int. B", "SA" -> "Grade S / Int. A", "6" -> "Grade 6"
function gradeText(g: string | null): string {
  if (!g) return ''
  const m = g.trim().toUpperCase().match(/^(\d+(?:\.\d+)?|[A-Z])([A-D])?$/)
  if (!m) return `Grade ${esc(g)}`
  return `Grade ${m[1]}${m[2] ? ' / Int. ' + m[2] : ''}`
}

// Category by simple rules (no one has to key it in): European / American brands = IMPORTS, sporty models = SPORTS & CUSTOM, the rest.
const IMPORT_BRANDS = ['BMW', 'MERCEDES', 'AUDI', 'VOLKSWAGEN', 'PORSCHE', 'VOLVO', 'MINI', 'LAND ROVER', 'JAGUAR', 'PEUGEOT', 'RENAULT', 'CITROEN', 'FIAT', 'ALFA', 'FERRARI', 'LAMBORGHINI', 'MASERATI', 'BENTLEY', 'ROLLS', 'MCLAREN', 'ASTON', 'JEEP', 'CHEVROLET', 'CADILLAC', 'FORD', 'DODGE', 'LOTUS', 'ABARTH', 'SMART']
const SPORT_RE = /\b(GR|GT-?R|GT86|86|BRZ|SUPRA|SKYLINE|FAIRLADY|Z\b|NSX|S660|S2000|ROADSTER|COPEN|RX-?[78]|EVO|LANCER EVOLUTION|WRX|STI|TYPE R|TYPE-R|NISMO|MR2|CELICA|SILVIA|CIVIC TYPE|LEVORG STI|IMPREZA STI|ALTO WORKS|JIMNY SIERRA|CUSTOM)\b/i
export function categoryFor(brand: string, model: string): string {
  const b = brand.toUpperCase()
  if (IMPORT_BRANDS.some((x) => b.includes(x))) return 'IMPORTS'
  if (SPORT_RE.test(model)) return 'SPORTS & CUSTOM'
  return 'MINIVANS & OTHER'
}

const fmtRM = (n: number) => 'RM ' + Math.round(n).toLocaleString('en-US')
const fmtYM = (s: string | null) => { if (!s) return null; const [y, m] = s.split('-').map(Number); return m ? `${MONTHS[m - 1]} ${y}` : String(y) }

const fmtJpy = (n: number) => '¥' + Math.round(n).toLocaleString('en-US')
const DASH = '<span class="dash">–</span>'

/** The two big pictures (front, interior) and the other photos of a lot (up to 4, so all 6 are on the page). */
export function reportPhotos(photos: unknown): { cover: string | null; interior: string | null; more: string[] } {
  const p: string[] = Array.isArray(photos) ? photos.filter((u) => typeof u === 'string') : []
  const cover = p[0] || null
  const interior = p.find((u) => /\/etc_01\./.test(u)) || p[2] || p[1] || null
  return { cover, interior, more: p.filter((u) => u !== cover && u !== interior).slice(0, 4) }
}

const num = (n: number) => Math.round(n).toLocaleString('en-US')

// National flags: the ready-made "flag-icons" package (same 4:3 shape for both). Embedded as pictures so they print inside the report window.
const jpSvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" id=\"flag-icons-jp\" viewBox=\"0 0 640 480\">\n  <defs>\n    <clipPath id=\"jp-a\">\n      <path fill-opacity=\".7\" d=\"M-88 32h640v480H-88z\"/>\n    </clipPath>\n  </defs>\n  <g fill-rule=\"evenodd\" stroke-width=\"1pt\" clip-path=\"url(#jp-a)\" transform=\"translate(88 -32)\">\n    <path fill=\"#fff\" d=\"M-128 32h720v480h-720z\"/>\n    <circle cx=\"523.1\" cy=\"344.1\" r=\"194.9\" fill=\"#bc002d\" transform=\"translate(-168.4 8.6)scale(.76554)\"/>\n  </g>\n</svg>"
const mySvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" id=\"flag-icons-my\" viewBox=\"0 0 640 480\">\n  <g clip-path=\"url(#my-a)\">\n    <path fill=\"#C00\" d=\"M0 0h640v480H0z\"/>\n    <path fill=\"#C00\" d=\"M0 0h640v34.3H0z\"/>\n    <path fill=\"#fff\" d=\"M0 34.3h640v34.3H0z\"/>\n    <path fill=\"#C00\" d=\"M0 68.6h640v34.3H0z\"/>\n    <path fill=\"#fff\" d=\"M0 102.9h640V137H0z\"/>\n    <path fill=\"#C00\" d=\"M0 137.1h640v34.3H0z\"/>\n    <path fill=\"#fff\" d=\"M0 171.4h640v34.3H0z\"/>\n    <path fill=\"#C00\" d=\"M0 205.7h640V240H0z\"/>\n    <path fill=\"#fff\" d=\"M0 240h640v34.3H0z\"/>\n    <path fill=\"#C00\" d=\"M0 274.3h640v34.3H0z\"/>\n    <path fill=\"#fff\" d=\"M0 308.6h640v34.3H0z\"/>\n    <path fill=\"#C00\" d=\"M0 342.9h640V377H0z\"/>\n    <path fill=\"#fff\" d=\"M0 377.1h640v34.3H0z\"/>\n    <path fill=\"#C00\" d=\"M0 411.4h640v34.3H0z\"/>\n    <path fill=\"#fff\" d=\"M0 445.7h640V480H0z\"/>\n    <path fill=\"#006\" d=\"M0 .5h320v274.3H0z\"/>\n    <path fill=\"#FC0\" d=\"m207.5 73.8 6 40.7 23-34-12.4 39.2 35.5-20.8-28.1 30 41-3.2-38.3 14.8 38.3 14.8-41-3.2 28.1 30-35.5-20.8 12.3 39.3-23-34.1-6 40.7-5.9-40.7-23 34 12.4-39.2-35.5 20.8 28-30-41 3.2 38.4-14.8-38.3-14.8 41 3.2-28.1-30 35.5 20.8-12.4-39.3 23 34.1zm-33.3 1.7a71 71 0 0 0-100 65 71 71 0 0 0 100 65 80 80 0 0 1-83.2 6.2 80 80 0 0 1-43.4-71.2 80 80 0 0 1 126.6-65\"/>\n  </g>\n  <defs>\n    <clipPath id=\"my-a\">\n      <path fill=\"#fff\" d=\"M0 0h640v480H0z\"/>\n    </clipPath>\n  </defs>\n</svg>"
const flagSrc = (svg: string) => 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg)
const JP_SRC = flagSrc(jpSvg), MY_SRC = flagSrc(mySvg)
const flag = (src: string, h: number) => `<img class="flag" src="${src}" style="height:${h}mm;width:${(h * 4 / 3).toFixed(2)}mm">`
const flagJp = (h: number) => flag(JP_SRC, h)
const flagMy = (h: number) => flag(MY_SRC, h)
const ARROW = '<svg viewBox="0 0 10 8" width="2.2mm" height="1.8mm"><path d="M0 0h10L5 8z" fill="#1d2b3a"/></svg>'

/** The last column: bid boxes (yen / RM), a 3-column table (title / yen / RM), the import price, the rate and the note. */
function priceColumn(c: ReportCar, view: ReportView = 'offer'): string {
  const row = (k: string, jpy: string, rm: string, cls = '') => `<div class="gr3 ${cls}"><span>${k}</span><em>${jpy}</em><b>${rm}</b></div>`
  const has = c.history_price_jpy != null && c.body_myr != null
  // internal copy: what the car costs us, then the margin, then what the customer pays
  const margin = view === 'internal' ? `
    ${row(`Margin${c.margin_pct != null ? ' ' + c.margin_pct + '%' : ''}`, '', c.margin_myr != null ? num(c.margin_myr) : DASH, 'mg')}
    ${row('Selling Price', '', c.sell_myr != null ? num(c.sell_myr) : DASH, 'sell')}` : ''
  return `<div class="mp">
    <div class="bid"><span></span><div>Please Offer<span class="cur">${flagJp(2.2)} JPY ${ARROW}</span></div><div>Please Offer<span class="cur">${flagMy(2.2)} RM ${ARROW}</span></div></div>
    ${row(view === 'offer' || view === 'internal' ? 'Body Price (History)' : 'Body Price', has ? fmtJpy(c.history_price_jpy!) : '', has ? num(c.body_myr!) : DASH, 'body')}
    ${row('Agent Fee &amp; Shipping', has ? fmtJpy(c.agent_jpy!) : '', has ? num(c.agent_myr!) : DASH)}
    <div class="red">
      ${row('Duty', '', c.duty_myr != null ? num(c.duty_myr) : '<span class="dash">on request</span>')}
      ${row('Port Clearance', '', num(c.port_myr))}
      ${row('Carrier Fee', '', num(c.inland_myr))}
      ${row('AP Fee', '', num(c.ap_fee_myr))}
    </div>
    ${row('Import Price', '', c.import_myr != null ? num(c.import_myr) : DASH, 'tot')}${margin}
    <div class="ft"><span>¥1 = RM ${c.rate}</span><span class="rd">Please minus those to offer</span></div>
  </div>`
}

/** "CHRYSLER JEEP" + "JEEP WRANGLER RUBICON" -> "CHRYSLER JEEP WRANGLER RUBICON" (no word twice where the brand ends and the model begins). */
export function carName(brand: string, model: string): string {
  const b = String(brand || '').trim(), m = String(model || '').trim()
  if (!b) return m
  if (!m) return b
  const bw = b.split(/\s+/), mw = m.split(/\s+/)
  for (let k = Math.min(bw.length, mw.length); k > 0; k--) {
    if (bw.slice(-k).join(' ').toUpperCase() === mw.slice(0, k).join(' ').toUpperCase()) return [...bw, ...mw.slice(k)].join(' ')
  }
  return `${b} ${m}`
}

/** Small coloured line under the car name: the docket and its yen amount. Not printed on the customer copy. */
function docketSub(c: ReportCar, view: ReportView): string {
  if (view === 'customer' || c.has_docket === undefined) return ''
  if (!c.has_docket) return '<div class="n2 none">Docket: none matched</div>'
  return `<div class="n2">Docket: ${esc(c.docket_name || '')}${c.docket_jpy != null ? ` <b>· ${fmtJpy(c.docket_jpy)}</b>` : ''}</div>`
}

function cardHtml(c: ReportCar, view: ReportView = 'offer'): string {
  const row = (k: string, v: unknown, cls = '') => `<div class="r ${cls}"><span>${k}</span><b>${esc(v || '—')}</b></div>`
  const firstReg = c.year ? (c.month ? `${MONTHS[c.month - 1]} ${c.year}` : String(c.year)) : null
  return `<div class="card">
    <div class="ch"><div class="lot">${esc(c.lot_no)}</div><div class="nm"><div class="n1">${esc(carName(c.brand, c.model))}</div>${docketSub(c, view)}</div><div class="gr">${gradeText(c.grade)}</div></div>
    <div class="cb mk${view === 'internal' ? ' int' : ''}">
      <div class="ph"><div>${c.cover ? `<img src="${esc(c.cover)}">` : ''}</div><div>${c.interior ? `<img src="${esc(c.interior)}">` : ''}</div></div>
      <div class="ph2">${[0, 1, 2, 3].map((i) => `<div>${c.more?.[i] ? `<img src="${esc(c.more[i])}">` : ''}</div>`).join('')}</div>
      <div class="sh">${c.sheet ? `<img src="${esc(c.sheet)}">` : ''}</div>
      <div class="sp">
        ${row('First reg.', firstReg)}${row('Mileage', c.mileage != null ? c.mileage.toLocaleString('en-US') + ' km' : null, 'bold')}${row('Model', c.code)}
        ${row('Engine', c.engine_cc ? c.engine_cc.toLocaleString('en-US') + ' cc' + (c.fuel ? ' / ' + c.fuel : '') : null)}
        ${row('Drive / seats', [c.drive, c.seats ? c.seats + ' seats' : null].filter(Boolean).join(' / ') || null)}
        ${row('Colour', c.color)}${row('Trans.', c.transmission, 'trans')}${row('Inspection', fmtYM(c.inspection_until))}
      </div>
      <div class="tx">
        <div><h4>Selling Points:</h4><p>${nl(c.sales_points)}</p></div>
        <div><h4>Inspection Note:</h4><p>${nl(c.inspector_report)}</p></div>
      </div>
      <div class="au"><h4>${c.one_price ? 'One price:' : 'Auction:'}</h4><div class="d">${fmtDate(c.auction_date)}</div><div class="t">${esc(c.deadline_time)}</div><div class="m">${c.one_price ? 'Offer ends<br>Malaysia time' : 'Bid deadline<br>Malaysia time'}</div><div class="v">${esc(c.venue)}</div>
        <div class="hp"><h4>${view === 'customer' ? 'Body Price:' : 'Body Price (History):'}</h4>${c.history_price_jpy ? `<div class="y">${flagJp(2.8)}<span>${fmtJpy(c.history_price_jpy)}</span></div>${c.body_myr != null ? `<div class="y">${flagMy(2.8)}<span>${fmtRM(c.body_myr)}</span></div>` : ''}` : DASH}</div></div>
      ${priceColumn(c, view)}
    </div>
  </div>`
}

const CSS = `
  @page { size: A4 landscape; margin: 0 }
  * { box-sizing: border-box }
  html, body { margin: 0; font-family: Arial, Helvetica, "Noto Sans JP", sans-serif; color: #1f2d3a; -webkit-print-color-adjust: exact; print-color-adjust: exact }
  .page { position: relative; overflow: hidden; width: 297mm; height: 210mm; background: #fff; break-after: page; page-break-after: always; border-top: 2.2mm solid #0a7b83; padding: 0 6.5mm }
  .page:last-child { break-after: auto; page-break-after: auto }
  .flag { vertical-align: middle; margin-right: .6mm; border: .15mm solid #d5dadd; object-fit: cover }
  h1 .flag { margin-right: 1.6mm; position: relative; top: -.4mm }
  h1 { margin: 5mm 0 0; font-size: 6.6mm; letter-spacing: .2mm; color: #1d2b3a }
  .cat { margin: 1.2mm 0 2.4mm; font-size: 2.9mm; color: #5b6770; text-transform: uppercase }
  .foot { position: absolute; right: 6.5mm; bottom: 3mm; font-size: 2.6mm; color: #6b7780 }
  .card { height: 58mm; border: .25mm solid #cfd8dc; margin-bottom: 3mm; overflow: hidden; background: #fff }
  .ch { display: flex; align-items: center; height: 7.4mm; background: #eef4f6 }
  .lot { width: 28.5mm; height: 100%; background: #0d7c84; color: #fff; font-weight: 700; font-size: 4.3mm; display: flex; align-items: center; padding-left: 2.4mm }
  .nm { padding-left: 3mm; flex: 1; min-width: 0; line-height: 1.1 }
  .nm .n1 { font-weight: 700; font-size: 3.6mm; color: #1d2b3a; white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
  .nm .n2 { font-size: 2.3mm; color: #0d7c84; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; margin-top: .2mm }
  .nm .n2 b { font-weight: 700; color: #b3262d }
  .nm .n2.none { color: #8a949b }
  .gr { padding-right: 2.2mm; color: #0d7c84; font-weight: 700; font-size: 3.1mm }
  .cb { display: grid; grid-template-columns: 37mm 62mm 46mm 1fr 28mm; grid-template-rows: 100%; height: calc(100% - 7.4mm) }
  .cb > div { min-height: 0; min-width: 0; overflow: hidden }
  .cb img { width: 100%; height: 100%; object-fit: cover; display: block }
  .sh img { object-fit: contain; object-position: center top }
  .ph { display: grid; grid-template-rows: 1fr 1fr; gap: 1.4mm; padding: 1mm 1.2mm 1mm 1mm }
  .ph > div { overflow: hidden; background: #f1f3f4 }
  .sh { padding: 1mm 2mm 1mm 2mm }
  .sp { padding: 1.4mm 2.6mm 0 3mm; border-left: .2mm solid #d9e0e3 }
  .r { display: flex; align-items: baseline; border-bottom: .2mm dashed #b9c4c9; font-size: 2.75mm; color: #1f2d3a; padding: 1.35mm 0 }
  .r span { width: 16mm; color: #6b7780; font-size: 2.5mm }
  .r b { font-weight: 400 } .r.bold b { font-weight: 700 }
  .r.trans span, .r.trans b { color: #b3262d; font-weight: 700 } .r.trans b { font-size: 3.8mm }
  .tx { padding: 1.6mm 3mm 0; border-left: .2mm solid #d9e0e3; border-right: .2mm solid #d9e0e3; display: grid; grid-template-rows: auto minmax(0, 1fr) }
  .tx > div { min-height: 0; overflow: hidden; overflow-wrap: anywhere }
  .tx > div + div { border-top: .2mm dashed #b9c4c9; padding-top: 1.4mm; margin-top: 1.2mm }
  .tx h4, .au h4 { margin: 0 0 .8mm; color: #0d7c84; font-size: 2.7mm; font-weight: 700 }
  .tx p { margin: 0; font-size: 2.55mm; line-height: 1.3 }
  .au { padding: 1.8mm 0 0 3.2mm; display: flex; flex-direction: column }
  .au .d { font-size: 2.7mm; color: #5b6770; margin-bottom: 1mm }
  .au .t { font-size: 4.5mm; font-weight: 700; color: #1d2b3a; margin-bottom: .6mm }
  .au .m { font-size: 2.5mm; color: #6b7780; line-height: 1.3 }
  .au .v { margin-top: 1.4mm; font-size: 2.8mm; font-weight: 700; color: #0d7c84 }
  /* 7 columns: the two big pictures (37), the other 4 pictures (18.5 = half of that, taken from the selling points / inspection note), sheet, details, text, auction, prices */
  .cb.mk { grid-template-columns: 37mm 18.5mm 52mm 44mm 45.5mm 31mm 1fr }
  .ph2 { display: grid; grid-template-rows: repeat(4, 1fr); gap: 1mm; padding: 1mm 1mm 1mm 0 }
  .ph2 > div { overflow: hidden; background: #f1f3f4 }
  .au .hp { margin: auto 0 0 -3.2mm; padding: 1.6mm 2.6mm 1.6mm 3.2mm; background: #eceff1 }
  .au .hp h4 { font-size: 2.3mm; margin-bottom: .6mm }
  .au .hp .y { display: flex; align-items: center; gap: 1.2mm; justify-content: space-between; font-size: 3.1mm; font-weight: 700; color: #1d2b3a; line-height: 1.35 }
  .au .dash { color: #8a949b }
  .r { padding: 1.15mm 0 }
  .mp { padding: 1.4mm 2.2mm 1.4mm 2.6mm; border-left: .2mm solid #d9e0e3; display: flex; flex-direction: column }
  .mp h4 { margin: 0 0 .5mm; color: #0d7c84; font-size: 2.4mm; font-weight: 700 }
  .mp .bid { display: grid; grid-template-columns: minmax(0, 1fr) 14.5mm 13.5mm; gap: 0 1mm; margin-bottom: 1mm }
  .mp .bid div { background: #ffc20e; color: #1d2b3a; text-align: center; font-size: 2.2mm; font-weight: 700; line-height: 1.25; padding: .9mm 0; display: block }
  .mp .bid .cur { display: flex; align-items: center; justify-content: center; gap: .6mm; white-space: nowrap; margin-top: .2mm }
  .mp .bid .flag { margin: 0 }
  .mp .bid svg { vertical-align: -.35mm }
  .mp .gr3 { display: grid; grid-template-columns: minmax(0, 1fr) 14.5mm 13.5mm; column-gap: 1mm; align-items: stretch; border-bottom: .2mm dashed #b9c4c9; font-size: 2.35mm; color: #1f2d3a; line-height: 1.15 }
  .mp .gr3 > * { padding: .55mm 0; display: flex; align-items: center }
  .mp .gr3 em { justify-content: flex-end; font-style: normal; font-weight: 700; text-align: right; white-space: nowrap; color: #1d2b3a; border-left: .2mm dashed #b9c4c9; margin-left: -.5mm; padding-right: .3mm }
  .mp .gr3 b { justify-content: flex-end; font-weight: 700; text-align: right; white-space: nowrap; border-left: .2mm dashed #b9c4c9; margin-left: -.5mm; padding-right: 1.3mm }
  .mp .gr3 > span { padding-left: 1.2mm }
  .mp .gr3.body { background: #eceff1 }
  .mp .gr3.tot { border-top: .35mm solid #1d2b3a; border-bottom: 0 }
  /* internal copy has 2 more price rows: a wider price column (so the labels fit on one line) and slimmer rows */
  .cb.mk.int { grid-template-columns: 37mm 18.5mm 52mm 44mm 30.5mm 31mm 1fr }
  .cb.int .tx { padding: 1.4mm 1.8mm 0 2mm } .cb.int .tx p { font-size: 2.25mm; line-height: 1.22 } .cb.int .tx h4 { font-size: 2.5mm }
  .cb.int .mp .gr3 > * { padding: .3mm 0 } .cb.int .mp .bid { margin-bottom: .6mm } .cb.int .mp .red { margin: .3mm 0 }
  .mp .gr3.mg { background: #fff4d6; border-bottom: .2mm dashed #b9c4c9 }
  .mp .gr3.sell { background: #0d7c84; color: #fff; border-bottom: 0 } .mp .gr3.sell b, .mp .gr3.sell span { color: #fff; font-size: 2.6mm }
  .tag { position: absolute; top: 4.6mm; right: 6.5mm; padding: 1mm 3mm; background: #b3262d; color: #fff; font-size: 3mm; font-weight: 700; letter-spacing: .2mm; border-radius: 1mm }
  .mp .red { border: .3mm dashed #d32f2f; margin: .5mm 0 }
  .mp .red .gr3 span { padding-left: .9mm } .mp .red .gr3 b { padding-right: 1mm }
  .mp .red .gr3:last-child { border-bottom: 0 }
  .mp .ft { display: flex; justify-content: space-between; align-items: baseline; gap: 1mm; margin-top: auto; padding: 0 1.3mm 0 1.2mm; font-size: 2.1mm; color: #6b7780 }
  .mp .ft .rd { color: #d32f2f }
  .mp .dash { color: #8a949b; font-weight: 400 }
`

const CATEGORY_ORDER = ['SPORTS & CUSTOM', 'IMPORTS', 'MINIVANS & OTHER']

/** The whole report as one HTML document (3 cars per A4 landscape page). */
export function buildReportHtml(cars: ReportCar[], title = '', view: ReportView = 'offer'): string {
  const groups = new Map<string, ReportCar[]>()
  const sorted = [...cars].sort((a, b) => CATEGORY_ORDER.indexOf(a.category) - CATEGORY_ORDER.indexOf(b.category))
  sorted.forEach((c) => { (groups.get(c.category) || groups.set(c.category, []).get(c.category)!).push(c) })
  const pages: { cat: string; cars: ReportCar[] }[] = []
  groups.forEach((list, cat) => { for (let i = 0; i < list.length; i += 3) pages.push({ cat, cars: list.slice(i, i + 3) }) })
  const tag = view === 'internal' ? '<div class="tag">INTERNAL COPY · margin shown · do not send to the customer</div>' : ''
  const body = pages.map((p, i) => `<section class="page">${tag}<h1>${title ? esc(title) : `${flagJp(5)} Japan Auction Vehicle Recommendation – ${flagMy(5)} AP Holder Malaysia`}</h1><div class="cat">${esc(p.cat)}</div>${p.cars.map((c) => cardHtml(c, view)).join('')}<div class="foot">${i + 1} of ${pages.length}</div></section>`).join('')
  const today = new Date().toISOString().slice(0, 10)
  const name = view === 'offer' ? 'Offer_Report' : view === 'internal' ? 'INTERNAL_Option' : 'Customer_Option'
  return `<!doctype html><html><head><meta charset="utf-8"><title>${name}_${today}_${cars.length}-Cars</title><style>${CSS}</style></head><body>${body}</body></html>`
}

export async function printOfferReport(cars: ReportCar[], title = '', view: ReportView = 'offer'): Promise<void> {
  const html = buildReportHtml(cars, title, view)

  const frame = document.createElement('iframe')
  frame.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0'
  document.body.appendChild(frame)
  frame.srcdoc = html
  await new Promise<void>((r) => { frame.onload = () => r() })
  const doc = frame.contentDocument!
  // wait for the pictures (at most 20 s) so none is missing from the PDF
  await Promise.race([
    Promise.all([...doc.images].map((im) => (im.complete ? null : new Promise((r) => { im.onload = im.onerror = r })))),
    new Promise((r) => setTimeout(r, 20000)),
  ])
  frame.contentWindow!.focus()
  frame.contentWindow!.print()
  setTimeout(() => frame.remove(), 60000)
}
