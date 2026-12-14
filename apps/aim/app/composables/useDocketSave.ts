import { confirmKey, dutyCostRow, isOwnChoice, type Docket } from '@aim/core'

/**
 * Choosing and saving the customs docket of one bidding car (staff). Shared by the car pages, the Walk-in page and the Offer report so all
 * ask the same question and save the same way. A USS car can give the docket to every car like it (useGroupDocket); "only this car" stays its own.
 * A car with no group (ASNET) is saved as before and remembered for the same car next time.
 */
export function useDocketSave() {
  const db = useDb()
  const refs = useReference()
  const groups = useGroupDocket()
  const { user } = useAuth()
  const rmf = (n: number | null | undefined) => (n == null ? '–' : 'RM ' + Math.round(n).toLocaleString('en-US'))
  // the answer of the box, used by the save() that follows it
  let pending: { id: string; scope: 'all' | 'one'; group: NonNullable<Awaited<ReturnType<typeof groups.groupOf>>> } | null = null
  /** What the last save did, for the page's message. */
  const done = { message: '' }

  const candidates = (lot: any, search = '') => groups.candidates(lot, search)

  /** What the duty would be with this docket (nothing is saved). */
  async function trial(d: Docket, lot: any) {
    const r = await refs.load()
    return dutyCostRow({ docket: d, regYear: lot.mfg_year, regMonth: lot.mfg_month || lot.first_reg_month, ref: r })
  }

  /** Some lists load only part of a car: the group needs all of it. What the page changed (a picked month) stays. */
  async function whole(lot: any) {
    if (['source', 'maker_code', 'car_code', 'model_family', 'model_code', 'engine_cc', 'transmission', 'vehicle_type'].every((c) => c in lot)) return lot
    const { data, error } = await db.from('lots').select('*').eq('id', lot.id).maybeSingle()
    if (error) throw error
    return { ...(data || {}), ...lot }
  }

  /** Asks first, in our own box. True when the person said yes. */
  async function confirm(d: Docket, lot: any, dutyMyr: number | null) {
    const name = `${lot.brand} ${lot.model}`
    const duty = dutyMyr != null ? `Customs duty will be ${rmf(dutyMyr)}.` : 'The duty cannot be worked out yet (the register date or the exchange rate is missing).'
    pending = null
    lot = await whole(lot)
    const group = await groups.groupOf(lot, 'bid')
    if (!group) return askYes(`Use the docket "${d.model}" for ${name} and save it? ${duty} The same car will use it next time too.`, { title: 'Save this docket', ok: 'Save docket' })
    const scope = await groups.choose(d, name, group.cars.length || 1, duty)
    if (scope) pending = { id: lot.id, scope, group }
    return !!scope
  }

  /** Saves the docket. Returns the duty row of this car (null when the duty cannot be worked out). */
  async function save(d: Docket, lot: any, reason = 'chosen by staff') {
    const r = await refs.load()
    const answer = pending && pending.id === lot.id ? pending : null
    pending = null
    lot = await whole(lot)
    // the auction data had no registration month and staff picked one: keep it on the car, so every page works the duty out the same way
    if (lot.pickedMonth) { const { error: me } = await db.from('lots').update({ mfg_month: lot.pickedMonth }).eq('id', lot.id); if (me) throw me; lot = { ...lot, mfg_month: lot.pickedMonth } }
    const { cost } = dutyCostRow({ docket: d, regYear: lot.mfg_year, regMonth: lot.mfg_month || lot.first_reg_month, ref: r, vehicleType: lot.vehicle_type })
    if (answer?.scope === 'all') {
      const n = await groups.save(d, answer.group.key, answer.group.cars, `${lot.brand} ${lot.model}`, { ...lot, kind: 'bid', key: answer.group.key })
      done.message = `Used for ${n} car${n === 1 ? '' : 's'} like this. New ones will use it too.`
      return cost
    }
    const why = isOwnChoice(reason) ? reason : 'chosen by staff: ' + reason
    const { error: de } = await db.from('lot_docket_decisions').upsert({ lot_id: lot.id, status: 'confirmed', docket_id: d.id, reason: why, decided_at: new Date().toISOString() }, { onConflict: 'lot_id' })
    if (de) throw de
    if (answer?.scope === 'one') done.message = 'Saved for this car only.'
    else {
      const { error: ce } = await db.from('docket_confirmations').upsert({ key: confirmKey(lot), docket_id: d.id, confirmed_by: user.value?.id, example_lot: lot.id }, { onConflict: 'key' })
      if (ce) throw ce
      done.message = 'Remembered for the same car next time.'
    }
    if (cost) { const { error: le } = await db.from('lot_costs').upsert({ lot_id: lot.id, ...cost, updated_at: new Date().toISOString() }, { onConflict: 'lot_id' }); if (le) throw le } else { await db.from('lot_costs').delete().eq('lot_id', lot.id) }
    return cost
  }

  return { candidates, trial, confirm, save, done }
}
