// "The same car" for a customs docket: USS maker code + USS model code + chassis code + grade + engine size + gearbox.
// USS picks these from its own lists, so they are the same every time. ASNET types its grades by hand: no group.
import { gradeNorm, hasJapanese } from './gradeEnglish.ts'

const chassis = (c: unknown) => String(c ?? '').toUpperCase().replace(/^[0-9A-Z]{2,4}-/, '').replace(/[^A-Z0-9]/g, '')
const gearbox = (t: unknown) => (/manual|mt|マニュアル/i.test(String(t || '')) ? 'MT' : t ? 'AT' : '?')
const words = (s: unknown) => String(s ?? '').normalize('NFKC').toUpperCase().replace(/\s+/g, ' ').trim()

/** The grade without the model name in front: "ALPHARD HYBRID Z" of model "ALPHARD HYBRID" -> "Z". */
function variant(full: unknown, model: unknown): string {
  let v = words(full)
  const m = words(model)
  if (m && v === m) return ''
  if (m && v.startsWith(m + ' ')) v = v.slice(m.length + 1)
  if (m.endsWith(' HYBRID') && v.startsWith('HYBRID ')) v = v.slice(7)
  return v
}

interface Car { source?: string | null; maker_code?: string | null; car_code?: string | null; model_code?: string | null; engine_cc?: number | null; transmission?: string | null; model?: string | null }

function key(c: Car, grade: string): string | null {
  const code = chassis(c.model_code)
  // a grade still in Japanese keeps its own spelling as its group, so it can be given a docket before it has an English name
  const g = hasJapanese(grade) ? String(grade).normalize('NFKC').replace(/\s+/g, '') : gradeNorm(grade)
  if ((c.source || 'uss') !== 'uss' || !c.maker_code || !c.car_code || !code || !g) return null
  return ['uss', c.maker_code, c.car_code, code, g, c.engine_cc ? Math.round(c.engine_cc / 100) * 100 : '?', gearbox(c.transmission)].join('|')
}

/** Group key of a One price car (the grade is its own column). */
export function onePriceGroupKey(o: Car & { grade?: string | null }): string | null {
  return key(o, variant(o.grade, o.model))
}

/** Group key of a bidding car (the grade is the end of the model name; lots.grade is the auction score). */
export function lotGroupKey(l: Car & { model_family?: string | null }): string | null {
  return l.model_family ? key(l, variant(l.model, l.model_family)) : null
}

/** A docket a person chose for one car. A choice for the whole group never writes over it. */
export const isOwnChoice = (reason: unknown) => /^(chosen by staff|confirmed by staff|staff:)/i.test(String(reason || ''))
export const GROUP_REASON = 'group choice'
