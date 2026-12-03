/** A form value kept as text ("1990", "1,990", "") as the number NumInput shows; empty or not a number = null. */
export const asNum = (v: unknown): number | null => { const t = String(v ?? '').replace(/,/g, '').trim(); return t === '' || Number.isNaN(Number(t)) ? null : Number(t) }
