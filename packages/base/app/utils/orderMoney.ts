import { fileBlob, filePut } from './fileStore'
// Order money (phase 4): shared words and formats. The figures themselves are worked out by the database (migration 80).
export const omFmt = (currency: string, n: unknown) => (currency === 'JPY' ? '¥' : 'RM') + Number(n || 0).toLocaleString('en-US', { maximumFractionDigits: 2 })
/** An amount in a foreign currency, with RM for Ringgit instead of MYR. */
export const omForeign = (cur?: string | null, amt?: number | string | null) => {
  const c = cur === 'MYR' ? 'RM' : (cur || '')
  return (c ? c + ' ' : '') + Number(amt || 0).toLocaleString('en-US', { minimumFractionDigits: 0, maximumFractionDigits: 2 })
}
export const omDay =(d?: string | null) => (d ? new Date(String(d).slice(0, 10) + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }) : '—')
export const omToday = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kuala_Lumpur' })
export const omWhat: Record<string, string> = { booking: 'Booking', deposit: 'Deposit', balance: 'Balance', other: 'Other payment', penalty: 'Penalty', refund: 'Refund' }
export const omRating: Record<string, { label: string; cls: string }> = { good: { label: 'Good', cls: 'ok' }, watch: { label: 'Watch', cls: 'warn' }, poor: { label: 'Poor', cls: 'bad' } }
export const omPayState: Record<string, { label: string; cls: string }> = {
  waiting: { label: 'Slip waiting for staff', cls: 'warn' }, recorded: { label: 'Waiting for admin', cls: 'warn' }, confirmed: { label: 'Confirmed', cls: 'ok' }, void: { label: 'Voided', cls: 'bad' },
}
export const omMissing = (e: any) => /money_|my_money|my_late|order-files|schema cache|does not exist|Could not find/i.test(String(e?.message || e))
export const OM_NOT_READY = 'Orders and money is not set up yet. Run supabase/migrations/80_order_money.sql in the Supabase SQL editor.'

/** What to do next with one order, for the staff lists. Most urgent first (lower rank = sooner). */
export function omAction(o: any): { rank: number; text: string; cls: string } {
  if (o.status !== 'open') return Number(o.refund_due) > 0 ? { rank: 2, text: 'Refund ' + omFmt(o.currency, o.refund_due), cls: 'bad' } : { rank: 9, text: 'Closed', cls: '' }
  if (Number(o.late_days) > 0) return { rank: 0, text: `Chase payment: ${o.late_days} ${o.late_days === 1 ? 'day' : 'days'} late`, cls: 'bad' }
  if (Number(o.waiting_n) > 0) return { rank: 1, text: 'Check and confirm money', cls: 'warn' }
  if (Number(o.refund_due) > 0) return { rank: 2, text: 'Refund ' + omFmt(o.currency, o.refund_due), cls: 'bad' }
  if (o.near) return { rank: 3, text: 'Remind: due ' + omDay(o.next_due), cls: 'warn' }
  if (o.kind === 'stock') return { rank: 8, text: 'In company stock', cls: '' }
  if (o.stage === 'Invoice to issue') return { rank: 4, text: 'Issue the invoice', cls: 'ac' }
  if (['Deposit paid, buy the car', 'Booking received, submit the loan', 'Agree the unit', 'Arrived, to deliver'].includes(o.stage)) return { rank: 5, text: o.stage, cls: 'ac' }
  if (o.stage === 'Fully paid' || (o.stage === 'Delivered' && !Number(o.outstanding))) return { rank: 6, text: 'Finish the order', cls: 'ac' }
  if (o.next_what && !o.next_due) return { rank: 7, text: `Collect ${String(omWhat[o.next_what] || o.next_what).toLowerCase()}`, cls: '' }
  return { rank: 8, text: 'Nothing to do now', cls: '' }
}

/** A WhatsApp link with a payment reminder (staff press it; nothing is sent by itself). */
export function omRemindLink(o: { phone?: string | null; party?: string; no: string; car: string; currency: string; next_amount?: number | null; next_what?: string | null; next_due?: string | null; late_days?: number }) {
  const num = String(o.phone || '').replace(/\D/g, '').replace(/^0/, '60')
  if (num.length < 9 || !o.next_what) return ''
  const when = Number(o.late_days) > 0 ? `was due ${omDay(o.next_due)} and is ${o.late_days} day(s) late` : o.next_due ? `is due ${omDay(o.next_due)}` : 'is waiting'
  return `https://wa.me/${num}?text=` + encodeURIComponent(`Hello ${o.party || ''}, a reminder for order ${o.no} (${o.car}): the ${o.next_what} of ${omFmt(o.currency, o.next_amount)} ${when}. Please use ${o.no.replace('-', '')} as the payment reference. Thank you.`)
}

/** A dealer payment reminder: one message for the deposit, one for the balance, one for both (staff press it; nothing is sent by itself). */
export type OmRemindPart = { what: 'Deposit' | 'Balance' | 'Payment'; pct: number; amount: number; due?: string | null; late: number }
export function omRemindDealerLink(o: { phone?: string | null; party?: string; no: string; invoice_no?: string | null; car: string; currency: string }, parts: OmRemindPart[]) {
  const num = String(o.phone || '').replace(/\D/g, '').replace(/^0/, '60')
  if (num.length < 9 || !parts.length) return ''
  const line = (p: OmRemindPart) => `${p.what} ${p.pct}%: ${omFmt(o.currency, p.amount)} ${p.late > 0 ? `was due ${omDay(p.due)} and is ${p.late} day(s) late` : p.due ? `is due ${omDay(p.due)}` : 'is waiting'}`
  const total = parts.reduce((a, p) => a + p.amount, 0)
  const text = `Hello ${o.party || ''}, a payment reminder for ${o.invoice_no ? 'invoice ' + o.invoice_no : 'order ' + o.no} (${o.car}).\n` + parts.map(line).join('\n') + (parts.length > 1 ? `\nTotal to pay: ${omFmt(o.currency, total)}` : '') + `\nPlease use ${o.no.replace('-', '')} as the payment reference. Thank you.`
  return 'https://wa.me/' + num + '?text=' + encodeURIComponent(text)
}

/**
 * A WhatsApp message about an issued dealer invoice. No phone number in the link: WhatsApp opens the list of chats and groups and staff choose where
 * it goes (a group too). Nothing is sent by itself, and a link cannot carry the PDF: save the invoice as PDF and attach it in WhatsApp.
 */
export function omInvoiceShareLink(o: { party_name?: string; invoice_no?: string; car: string; deposit_due?: string | null; balance_due?: string | null; dep_value?: number | null }, c: { total: number; deposit: number; outstanding?: number }, currency = 'JPY') {
  const full = Number(o.dep_value) >= 100
  const lines = [
    `Hello ${o.party_name || ''},`,
    `Invoice ${o.invoice_no || ''} for ${o.car}.`,
    `Total: ${omFmt(currency, c.total)}`,
    full ? `Payment: ${omFmt(currency, c.deposit)}, due ${omDay(o.deposit_due)}` : `Deposit (${o.dep_value}%): ${omFmt(currency, c.deposit)}, due ${omDay(o.deposit_due)}`,
    ...(!full && o.balance_due ? [`Balance: ${omFmt(currency, Math.max(c.total - c.deposit, 0))}, due ${omDay(o.balance_due)}`] : []),
    `Please use ${String(o.invoice_no || '').replace(/[^A-Za-z0-9]/g, '')} as the payment reference. The invoice PDF is attached. Thank you.`,
  ]
  return 'https://wa.me/?text=' + encodeURIComponent(lines.join('\n'))
}

/** The payment terms a dealer invoice may use: deposit % (the rest is the balance); 100 is one payment. The days default to 7 and 7. */
export const OM_TERM_PCTS = [20, 30, 40, 50, 100]
export const OM_DEFAULT_DAYS = { dep: 7, bal: 7 }
export const omTermLabel = (pct: number) => (Number(pct) >= 100 ? '100% one-time payment' : `${Number(pct)}% deposit, ${100 - Number(pct)}% balance`)
/** a name for a saved term: the label, and the days when they are not the usual 7 and 7 */
export const omTermName = (pct: number, dep: number, bal: number) => omTermLabel(pct) + (dep === OM_DEFAULT_DAYS.dep && (Number(pct) >= 100 || bal === OM_DEFAULT_DAYS.bal) ? '' : ` (${dep} d / ${Number(pct) >= 100 ? 0 : bal} d)`)
export type OmTermOption = { key: string; label: string; pct: number; dep: number; bal: number; termId: string | null }
/** the dropdown of a dealer's invoice: the saved terms first (the main one marked), then the standard ones that are not saved yet */
export function omTermOptions(saved: any[], dep: number, bal: number, extraPct?: number | null): OmTermOption[] {
  const out: OmTermOption[] = saved.map((t) => ({ key: t.id, termId: t.id, pct: Number(t.deposit_pct), dep: Number(t.deposit_days), bal: Number(t.balance_days), label: omTermName(Number(t.deposit_pct), Number(t.deposit_days), Number(t.balance_days)) + (t.is_main ? '  (main)' : '') }))
  for (const p of OM_TERM_PCTS) if (!saved.some((t) => Number(t.deposit_pct) === p && Number(t.deposit_days) === dep && (p >= 100 || Number(t.balance_days) === bal))) out.push({ key: 'p' + p, termId: null, pct: p, dep, bal, label: omTermLabel(p) })
  if (extraPct != null && Number(extraPct) > 0 && !out.some((o) => o.pct === Number(extraPct))) out.push({ key: 'c', termId: null, pct: Number(extraPct), dep, bal, label: omTermLabel(Number(extraPct)) })
  return out
}

export function omCsv(name: string, rows: (string | number)[][]) {
  const text = rows.map((r) => r.map((c) => { const s = String(c ?? ''); const safe = /^[=+\-@]/.test(s) && isNaN(Number(s)) ? "'" + s : s; return /[",\n]/.test(safe) ? '"' + safe.replace(/"/g, '""') + '"' : safe }).join(',')).join('\r\n')
  const a = document.createElement('a')
  a.href = URL.createObjectURL(new Blob(['﻿' + text], { type: 'text/csv' })); a.download = name; a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 2000)
}

const OK_TYPES = ['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic']
/** Puts one file in the private order folder; returns its path. */
export async function omUpload(db: any, folder: string, orderId: string, file: File) {
  if (!OK_TYPES.includes(file.type)) throw new Error('Choose a PDF or a photo (JPG, PNG)')
  if (file.size > 10 * 1024 * 1024) throw new Error('The file is larger than 10 MB')
  const path = `${folder}/${orderId}/${Date.now()}-${file.name.replace(/[^A-Za-z0-9._-]+/g, '_').slice(-80)}`
  await filePut(db, 'order-files/' + path, file)
  return path
}
export async function omOpenFile(db: any, path: string) {
  const w = window.open('', '_blank')
  try {
    const blob = await fileBlob(db, 'order-files/' + path)
    if (!blob) throw new Error('The file cannot be found')
    const url = URL.createObjectURL(blob); setTimeout(() => URL.revokeObjectURL(url), 120_000)
    if (w) w.location.href = url
    else window.location.href = url
  } catch (e) { w?.close(); throw e }
}
