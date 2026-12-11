// Reads a bank statement (CSV or PDF) in the browser. Nothing is sent anywhere until the user presses Save.
// Built for the Japanese net-bank format: 日付, 内容, 出金金額(円), 入金金額(円), 残高(円), newest line first.
// The running balance is the proof the file was read right: each line's balance = the older line's balance + money in - money out.

export type StmtLine = { date: string; desc: string; out: number; in: number; bal: number }
export type Stmt = {
  lines: StmtLine[]           // oldest first
  accountNo: string | null
  branch: string | null
  from: string | null
  to: string | null
  opening: number
  closing: number
  totalIn: number
  totalOut: number
  chainOk: boolean
  chainBreak: number | null   // 1-based line (oldest first) where the balance stops adding up
  kind: 'csv' | 'pdf'
}

const norm = (s: string) => s.normalize('NFKC').replace(/\s+/g, ' ').trim()
const num = (s: string) => {
  const t = norm(s).replace(/[,円\s]/g, '')
  if (t === '' || t === '-') return 0
  const n = Number(t)
  if (!Number.isFinite(n)) throw new Error('Cannot read the number "' + s + '"')
  return n
}
const iso = (y: string, m: string, d: string) => `${y}-${String(+m).padStart(2, '0')}-${String(+d).padStart(2, '0')}`

/** Split CSV text into rows of cells, understanding "quoted, cells". */
export function csvRows(text: string): string[][] {
  const rows: string[][] = []
  let cell = '', row: string[] = [], q = false
  const t = text.replace(/^﻿/, '')
  for (let i = 0; i < t.length; i++) {
    const c = t[i]
    if (q) { if (c === '"') { if (t[i + 1] === '"') { cell += '"'; i++ } else q = false } else cell += c }
    else if (c === '"') q = true
    else if (c === ',') { row.push(cell); cell = '' }
    else if (c === '\n' || c === '\r') { if (c === '\r' && t[i + 1] === '\n') i++; row.push(cell); cell = ''; if (row.some((x) => x.trim() !== '')) rows.push(row); row = [] }
    else cell += c
  }
  row.push(cell); if (row.some((x) => x.trim() !== '')) rows.push(row)
  return rows
}

/** Decode a CSV file: Shift-JIS first (what the bank sends), UTF-8 if that looks wrong. */
export function decodeCsv(buf: ArrayBuffer): string {
  const utf = new TextDecoder('utf-8', { fatal: false }).decode(buf)
  if (/日付|内容/.test(utf)) return utf
  return new TextDecoder('shift_jis').decode(buf)
}

/** Lines in the order they appear in the file → verified statement. */
function finish(raw: StmtLine[], kind: 'csv' | 'pdf', meta: { accountNo?: string | null; branch?: string | null; from?: string | null; to?: string | null }): Stmt {
  if (!raw.length) throw new Error('No statement lines were found in this file')
  // the bank lists newest first; decide the direction from the balances so either order works
  const chain = (a: StmtLine[]) => { let bad: number | null = null; for (let i = 1; i < a.length; i++) if (a[i - 1].bal + a[i].in - a[i].out !== a[i].bal) { bad = i + 1; break } return bad }
  const asc = [...raw].reverse()
  const bAsc = chain(asc), bRaw = chain(raw)
  const lines = bAsc === null || (bRaw !== null && bAsc <= bRaw) ? asc : raw
  const brk = lines === asc ? bAsc : bRaw
  const opening = lines[0].bal - lines[0].in + lines[0].out
  const dates = lines.map((l) => l.date).sort()
  return {
    lines, accountNo: meta.accountNo || null, branch: meta.branch || null,
    from: meta.from || dates[0], to: meta.to || dates[dates.length - 1],
    opening, closing: lines[lines.length - 1].bal,
    totalIn: lines.reduce((s, l) => s + l.in, 0), totalOut: lines.reduce((s, l) => s + l.out, 0),
    chainOk: brk === null, chainBreak: brk, kind,
  }
}

export function parseCsvStatement(text: string): Stmt {
  const rows = csvRows(text).map((r) => r.map((c) => c.trim()))
  const hi = rows.findIndex((r) => r.length >= 5 && /日付|date/i.test(norm(r[0])))
  const body = hi >= 0 ? rows.slice(hi + 1) : rows
  const raw: StmtLine[] = []
  for (const r of body) {
    const m = norm(r[0] || '').match(/^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$/)
    if (!m || r.length < 5) continue
    raw.push({ date: iso(m[1], m[2], m[3]), desc: norm(r[1] || ''), out: num(r[2]), in: num(r[3]), bal: num(r[4]) })
  }
  return finish(raw, 'csv', {})
}

/** PDF text, one string per visual line → verified statement. */
export function parsePdfStatementLines(textLines: string[]): Stmt {
  const lines = textLines.map(norm).filter(Boolean)
  const raw: StmtLine[] = []
  let accountNo: string | null = null, branch: string | null = null, from: string | null = null, to: string | null = null
  for (const l of lines) {
    const a = l.match(/口座番号\s*[:：]?\s*(\d{4,})/); if (a && !accountNo) accountNo = a[1]
    const b = l.match(/支店番号\s*[:：]?\s*(\d{1,4})/); if (b && !branch) branch = b[1]
    const p = l.match(/(\d{4})年\s*(\d{1,2})月\s*(\d{1,2})日\s*[~〜-]\s*(\d{4})年\s*(\d{1,2})月\s*(\d{1,2})日/)
    if (p && !from) { from = iso(p[1], p[2], p[3]); to = iso(p[4], p[5], p[6]) }
    const m = l.match(/^(\d{4})年(\d{1,2})月(\d{1,2})日\s+(.+?)\s+([\d,]+)\s+([\d,]+)\s+([\d,]+)$/)
    if (m) raw.push({ date: iso(m[1], m[2], m[3]), desc: m[4], out: num(m[5]), in: num(m[6]), bal: num(m[7]) })
  }
  return finish(raw, 'pdf', { accountNo, branch, from, to })
}

/** Read a PDF with pdf.js (loaded only when a PDF is chosen). */
export async function pdfTextLines(buf: ArrayBuffer): Promise<string[]> {
  const pdfjs: any = await import('pdfjs-dist/build/pdf.mjs')
  // the worker code is loaded with the page code (no separate file to fetch) and runs on the main thread: a statement is small
  ;(globalThis as any).pdfjsWorker = await import('pdfjs-dist/build/pdf.worker.min.mjs')
  const doc = await pdfjs.getDocument({ data: new Uint8Array(buf) }).promise
  const out: string[] = []
  for (let n = 1; n <= doc.numPages; n++) {
    const page = await doc.getPage(n)
    const tc = await page.getTextContent()
    const items = (tc.items as any[]).filter((i) => 'str' in i && String(i.str).trim() !== '').map((i) => ({ s: String(i.str), x: i.transform[4] as number, y: i.transform[5] as number }))
    items.sort((a, b) => (Math.abs(b.y - a.y) > 3 ? b.y - a.y : a.x - b.x))
    let cur: typeof items = [], y = Infinity
    const flush = () => { if (cur.length) out.push(cur.sort((a, b) => a.x - b.x).map((i) => i.s).join(' ')); cur = [] }
    for (const it of items) { if (Math.abs(it.y - y) > 3) { flush(); y = it.y } cur.push(it) }
    flush()
  }
  return out
}

export async function readStatementFile(file: File): Promise<Stmt> {
  const buf = await file.arrayBuffer()
  if (/\.pdf$/i.test(file.name) || file.type === 'application/pdf') return parsePdfStatementLines(await pdfTextLines(buf))
  return parseCsvStatement(decodeCsv(buf))
}
