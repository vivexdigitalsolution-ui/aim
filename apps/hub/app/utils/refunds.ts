/** Refunds that should come back: names, who pays each back, and where one stands. Used by the Refunds list and Record refund received. */
export const REFUND_SELECT = 'id,file_id,item_key,label,party,amount_jpy,refundable_jpy,refund_status,refund_received,refund_submitted,refund_receipt_id,car_files!file_id(no,brand,model,grade,mfg_year,party_name,result,dereg_on)'
export const REFUND_TYPES: Record<string, [string, string]> = { sst: ['Consumption tax', '消費税'], recycling: ['Recycle fee', 'リサイクル預託金'], auto_tax: ['Automobile tax', '自動車税'] }
export type RefundCat = 'not' | 'submitted' | 'confirm' | 'returned' | 'lost'

/** money can only be waited for on a car that was bought; anything already marked stays visible */
export const refundShown = (r: any) => r.car_files?.result === 'won' || r.refund_status !== 'waiting' || !!r.refund_receipt_id

/** consumption tax: the tax office. Recycle fee: the recycling centre (JARC). Anything else: the auction it was paid to */
export const refundSource = (r: any): 'tax_office' | 'jarc' | 'auction' => (r.item_key === 'sst' ? 'tax_office' : r.item_key === 'recycling' ? 'jarc' : 'auction')

/** the line of a receipt that pays this cost (a purchase invoice edit gives the cost a new id, so fall back to car and cost) */
export function receiptLine(receipt: any, r: any) {
  const lines: any[] = receipt?.lines || []
  return lines.find((l) => l.cost_id === r.id) || lines.find((l) => l.file_id === r.file_id && (l.item_key || l.label) === (r.item_key || r.label)) || null
}

export function refundCat(r: any, receipt: any): RefundCat {
  if (r.refund_status === 'lost') return 'lost'
  if (r.refund_status === 'returned') return 'returned'
  if (receipt) return 'confirm'
  return r.refund_submitted ? 'submitted' : 'not'
}

/** make, model, grade, year. A grade that already starts with the model ("GLA" / "GLA 35 4MATIC") does not say it twice */
export function refundCarName(r: any) {
  const f = r.car_files || {}, model = String(f.model || '').trim(), grade = String(f.grade || '').trim()
  return [f.brand, model && `${grade} `.toLowerCase().startsWith(`${model.toLowerCase()} `) ? '' : model, grade, f.mfg_year].filter(Boolean).join(' ')
}
