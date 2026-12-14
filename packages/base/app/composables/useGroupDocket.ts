import { dutyCostRow, docketPool, docketBrand, lotGroupKey, onePriceGroupKey, type Docket } from '@aim/core'

/** One car of a group: a bidding car ('bid', table lots) or a One price car ('op', table one_price_lots). */
export interface GroupCar { kind: 'bid' | 'op'; id: string; key: string; [column: string]: any }

const BID = 'id,source,brand,model,model_family,maker_code,car_code,model_code,engine_cc,transmission,mfg_year,mfg_month,first_reg_month,vehicle_type,lot_no,venue'
const OP = 'id,source,brand,model,grade,grade_ja,maker_code,car_code,model_code,engine_cc,transmission,mfg_year,mfg_month,first_reg_month,vehicle_type,venue,docket_id,docket_status,docket_reason'

/**
 * One docket for a group of the same car (staff). The group is core carGroup: USS model + chassis code + grade + engine size + gearbox.
 * Saving works the duty out for every open car of the group here and hands it to the database (docket_group_save).
 */
export function useGroupDocket() {
  const db = useDb()
  const refs = useReference()

  async function paged(build: () => any) {
    const out: any[] = []
    for (let from = 0; ; from += 1000) {
      const { data, error } = await build().range(from, from + 999)
      if (error) throw error
      out.push(...(data || []))
      if ((data || []).length < 1000) return out
    }
  }

  /** Open USS cars that belong to a group: all of them, or those of one USS model. */
  async function openCars(model?: { maker_code: string; car_code: string }): Promise<GroupCar[]> {
    const only = (q: any) => (model ? q.eq('maker_code', model.maker_code).eq('car_code', model.car_code) : q)
    const [bid, op] = await Promise.all([
      paged(() => only(db.from('lots').select(BID).eq('source', 'uss').eq('my_eligible', true).gt('bid_deadline', new Date().toISOString())).order('id')),
      paged(() => only(openOffers(db.from('one_price_lots').select(OP).eq('source', 'uss'))).order('id')),
    ])
    return [...bid.map((c) => ({ ...c, kind: 'bid' as const, key: lotGroupKey(c) })), ...op.map((c) => ({ ...c, kind: 'op' as const, key: onePriceGroupKey(c) }))].filter((c): c is GroupCar => !!c.key)
  }

  /** The group of one car with its open cars, or null (ASNET, no grade or chassis code, or before database update 150). */
  async function groupOf(car: any, kind: 'bid' | 'op') {
    const key = kind === 'bid' ? lotGroupKey(car) : onePriceGroupKey(car)
    if (!key) return null
    const ready = await db.from('docket_groups').select('key').limit(1)
    if (ready.error) return null
    const cars = (await openCars(car)).filter((c) => c.key === key)
    return { key, cars }
  }

  /** The dockets to choose from: the ones that fit the car's chassis code, or every docket of its make that matches the search. */
  function candidates(car: any, search = ''): Docket[] {
    const r = refs.data.value
    if (!r || !car) return []
    const words = search.trim().toUpperCase().split(/\s+/).filter(Boolean), brand = docketBrand(car.brand)
    if (!words.length) { const p = docketPool(r.dockets, car).pool; if (p.length) return p.slice(0, 30) }
    return r.dockets.filter((d) => docketBrand(d.brand) === brand && (!d.currency_code || d.currency_code === 'JPY') && words.every((w) => d.model.toUpperCase().includes(w))).slice(0, 30)
  }

  async function costOf(d: Docket, car: any) {
    const r = await refs.load()
    return dutyCostRow({ docket: d, regYear: car.mfg_year, regMonth: car.mfg_month || car.first_reg_month, ref: r, vehicleType: car.vehicle_type }).cost
  }

  /** Saves the docket for the group. `take` = the car on screen: it follows the group even if it had its own docket. Returns the number of cars set. */
  async function save(d: Docket, key: string, cars: GroupCar[], label: string, take?: any): Promise<number> {
    if (take && !cars.some((c) => c.id === take.id)) cars = [...cars, take]
    const rows = []
    for (const c of cars) {
      const car = take && c.id === take.id ? { ...c, ...take } : c
      const cost = await costOf(d, car)
      rows.push({ kind: c.kind, id: c.id, age_months: cost?.age_months ?? null, duty_myr: cost?.duty_myr ?? null, duty_after_matang_myr: cost?.duty_after_matang_myr ?? null, matang_from: cost?.matang_from ?? null })
    }
    const first = cars[0] || take
    const { data, error } = await db.rpc('docket_group_save', { p_key: key, p_docket: d.id, p_info: { maker_code: first?.maker_code, car_code: first?.car_code, label }, p_cars: rows, p_take: take?.id || null })
    if (error) throw error
    return Number(data) || 0
  }

  async function stop(key: string, cars: GroupCar[]) {
    const { error } = await db.rpc('docket_group_stop', { p_key: key, p_cars: cars.map((c) => ({ kind: c.kind, id: c.id })) })
    if (error) throw error
  }

  /** "Only this car" for a One price car. `car.mfg_month` is saved too when staff picked it here. */
  async function saveOnePrice(d: Docket, car: any) {
    const cost = await costOf(d, car)
    const { error } = await db.rpc('docket_one_price_save', { p_id: car.id, p_docket: d.id, p_cost: { ...(cost || {}), mfg_month: car.mfg_month || null } })
    if (error) throw error
    return cost
  }

  /** The box every page shows before saving. 'all' = the whole group, 'one' = this car only, null = not saved. */
  async function choose(d: Docket, name: string, count: number, dutyText: string, cancel = 'Cancel'): Promise<'all' | 'one' | null> {
    const answer = await askChoice(`Use the docket "${d.model}" for ${name}? ${dutyText} Cars like this that arrive later follow it too, unless you pick "Only this car". A car where you chose a different docket keeps its own.`,
      { title: 'Save this docket', ok: count === 1 ? 'Use for cars like this' : `Use for all ${count} cars like this`, alt: 'Only this car', cancel })
    return answer === 'ok' ? 'all' : answer === 'alt' ? 'one' : null
  }

  return { openCars, groupOf, candidates, costOf, save, stop, saveOnePrice, choose }
}
