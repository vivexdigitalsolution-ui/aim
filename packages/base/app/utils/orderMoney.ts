// Order money (phase 4): shared words and formats. The figures themselves are worked out by the database (migration 80).
export const omFmt = (currency: string, n: unknown) => (currency === 'JPY' ? '¥' : 'RM') + Number(n || 0).toLocaleString('en-US', { maximumFractionDigits: 2 })
export const omDay = (d?: string | null) => (d ? new Date(String(d).slice(0, 10) + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }) : '—')
export const omToday = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kuala_Lumpur' })
export const omWhat: Record<string, string> = { booking: 'Booking', deposit: 'Deposit', balance: 'Balance', other: 'Other payment', refund: 'Refund' }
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
  const { error } = await db.storage.from('order-files').upload(path, file, { contentType: file.type })
  if (error) throw error
  return path
}
export async function omOpenFile(db: any, path: string) {
  const w = window.open('', '_blank')
  const { data, error } = await db.storage.from('order-files').createSignedUrl(path, 120)
  if (error || !data?.signedUrl) { w?.close(); throw error || new Error('The file cannot be opened') }
  if (w) w.location.href = data.signedUrl
  else window.location.href = data.signedUrl
}
