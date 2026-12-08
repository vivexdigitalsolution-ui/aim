import { confirmKey, dutyCostRow, docketPool, docketBrand, type Docket } from '@aim/core'

/**
 * Choosing and saving the customs docket of one car (staff). Shared by the car page and the Offer report so both
 * ask the same question and save the same way: the car's decision, the "same car next time" memory, and its duty.
 */
export function useDocketSave() {
  const db = useDb()
  const refs = useReference()
  const { user } = useAuth()
  const rmf = (n: number | null | undefined) => (n == null ? '–' : 'RM ' + Math.round(n).toLocaleString('en-US'))

  /** The dockets to choose from: the ones that fit the car's chassis code, or every docket of its make that matches the search. */
  function candidates(lot: any, search = ''): Docket[] {
    const r = refs.data.value
    if (!r || !lot) return []
    const s = search.trim().toUpperCase(), brand = docketBrand(lot.brand)
    if (!s) { const p = docketPool(r.dockets, lot).pool; if (p.length) return p.slice(0, 30) }
    return r.dockets.filter((d) => docketBrand(d.brand) === brand && (!d.currency_code || d.currency_code === 'JPY') && (!s || d.model.toUpperCase().includes(s))).slice(0, 30)
  }

  /** What the duty would be with this docket (nothing is saved). */
  async function trial(d: Docket, lot: any) {
    const r = await refs.load()
    return dutyCostRow({ docket: d, regYear: lot.mfg_year, regMonth: lot.mfg_month || lot.first_reg_month, ref: r })
  }

  /** Asks first, in our own box. True when the person said yes. */
  async function confirm(d: Docket, lot: any, dutyMyr: number | null) {
    const name = `${lot.brand} ${lot.model}`
    const duty = dutyMyr != null ? `Customs duty will be ${rmf(dutyMyr)}.` : 'The duty cannot be worked out yet (the register date or the exchange rate is missing).'
    return askYes(`Use the docket "${d.model}" for ${name} and save it? ${duty} The same car will use it next time too.`, { title: 'Save this docket', ok: 'Save docket' })
  }

  /** Saves the docket for the car. Returns the duty row (null when the duty cannot be worked out). */
  async function save(d: Docket, lot: any, reason = 'chosen by staff') {
    const r = await refs.load()
    // the auction data had no registration month and staff picked one: keep it on the car, so every page works the duty out the same way
    if (lot.pickedMonth) { const { error: me } = await db.from('lots').update({ mfg_month: lot.pickedMonth }).eq('id', lot.id); if (me) throw me; lot = { ...lot, mfg_month: lot.pickedMonth } }
    const { error: de } = await db.from('lot_docket_decisions').upsert({ lot_id: lot.id, status: 'confirmed', docket_id: d.id, reason, decided_at: new Date().toISOString() }, { onConflict: 'lot_id' })
    if (de) throw de
    const { error: ce } = await db.from('docket_confirmations').upsert({ key: confirmKey(lot), docket_id: d.id, confirmed_by: user.value?.id, example_lot: lot.id }, { onConflict: 'key' })
    if (ce) throw ce
    const { cost } = dutyCostRow({ docket: d, regYear: lot.mfg_year, regMonth: lot.mfg_month || lot.first_reg_month, ref: r })
    if (cost) { const { error: le } = await db.from('lot_costs').upsert({ lot_id: lot.id, ...cost, updated_at: new Date().toISOString() }, { onConflict: 'lot_id' }); if (le) throw le } else { await db.from('lot_costs').delete().eq('lot_id', lot.id) }
    return cost
  }

  return { candidates, trial, confirm, save }
}
