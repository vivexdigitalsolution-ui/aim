'use strict'

/**
 * lib/lotdecision.js — the docket decision for ONE lot (v2): the free rule and Claude both pick, then they are compared (core decideDocket).
 *   group     -> staff chose a docket for the group of this car (docket_groups, key = core carGroup): used, no AI call, status confirmed
 *   confirmed -> a person confirmed this exact car before (docket_confirmations, key = core confirmKey): used, no AI call
 *   trusted   -> rule and AI chose the same docket: used
 *   review    -> they differ / only one picked / the AI did not run: NOT used, a person checks
 *   none      -> no docket
 * A lot marked exact_only (ASNET cars) is matched strictly instead (core exactDocket): the whole name and the chassis code must be the
 * docket's, otherwise it is for a person to pick. Claude is not asked. A docket a person confirmed still comes first.
 * Claude only chooses among the dockets the rule already narrowed (core docketPool); an empty list costs no AI call.
 * Pure of the database except saveDecision() / saveFeatures(). `ask` is lib/claude.ask (or a fake).
 */

async function decideLot({ lot, code, ref, ask }) {
  const C = ref.duty   // the whole @aim/core module
  const car = { brand: lot.brand, model: lot.model, model_code: code, engine_cc: lot.engine_cc, transmission: lot.transmission, seats: lot.seats }
  const key = C.confirmKey(car)
  // a One price car brings its group key with it (its grade column is not a bidding car's)
  const groupKey = lot.group_key !== undefined ? lot.group_key : C.lotGroupKey({ ...lot, model_code: code })
  const chosen = (groupKey && ref.groups?.get(groupKey)) || null
  if (chosen) return { decision: { status: 'confirmed', docket: chosen, reason: C.GROUP_REASON }, ruleDocket: null, ruleReason: null, ai: null, aiError: null, key }
  const confirmed = ref.confirmations?.get(key) || null
  if (lot.exact_only && !confirmed) {
    const x = C.exactDocket(ref.dockets, car)
    const decision = { status: x.docket ? 'trusted' : x.candidates.length ? 'review' : 'none', docket: x.docket, reason: x.reason }
    return { decision, ruleDocket: x.docket, ruleReason: x.reason, ai: null, aiError: null, key }
  }
  const g = C.guessDocket(ref.dockets, { ...car, family: ref.families?.get(lot.maker_code + '|' + lot.car_code) || null, sheet_text: [lot.sales_points, lot.notes, lot.notes_en, lot.inspector_report, lot.inspector_report_en, lot.equipment].filter(Boolean).join(' ') })
  let ai = null, aiError = null
  if (!confirmed) {
    const { pool } = C.docketPool(ref.dockets, car)
    if (!pool.length) ai = { docket: null, confidence: null, reason: 'no candidate' }
    else if (ask) {
      try { ai = await C.aiPickDocket({ lot: { ...lot, model_code: code }, pool, ask }) } catch (e) { aiError = e.message }
    }
  }
  const decision = C.decideDocket({ confirmed, rule: g.docket, ai })
  return { decision, ruleDocket: g.docket, ruleReason: g.reason, ai, aiError, key }
}

/** Save what was decided (one row per lot). Returns an error message or null. */
async function saveDecision(supabase, lotId, r) {
  const d = r.decision
  const row = {
    lot_id: lotId, status: d.status, docket_id: d.docket?.id || null, rule_docket_id: r.ruleDocket?.id || null, ai_docket_id: r.ai?.docket?.id || null,
    ai_confidence: r.ai?.confidence || null, ai_words: (r.ai?.words || '').slice(0, 200) || null, ai_reason: (r.ai?.reason || '').slice(0, 300) || null,
    reason: (d.reason + (r.aiError ? ' (AI error: ' + r.aiError + ')' : '')).slice(0, 400), decided_at: new Date().toISOString(),
  }
  const { error } = await supabase.from('lot_docket_decisions').upsert(row, { onConflict: 'lot_id' })
  return error ? error.message : null
}

/** True when staff chose a docket for this very car: no reading or group writes over it. */
async function hasOwnChoice(supabase, ref, lotId) {
  const { data, error } = await supabase.from('lot_docket_decisions').select('reason').eq('lot_id', lotId).maybeSingle()
  if (error) throw new Error(error.message)
  return ref.duty.isOwnChoice(data?.reason)
}

/** Replace a lot's features (delete + insert). `features` = core normalizeFeatures() output. */
async function saveFeatures(supabase, lotId, features) {
  const del = await supabase.from('lot_features').delete().eq('lot_id', lotId)
  if (del.error) return del.error.message
  if (!features.length) return null
  const { error } = await supabase.from('lot_features').insert(features.map((f) => ({ lot_id: lotId, key: f.key, label: f.label, grp: f.group || 'Other', source: f.source || 'unknown', evidence: (f.evidence || '').slice(0, 200) || null })))
  return error ? error.message : null
}

module.exports = { decideLot, saveDecision, saveFeatures, hasOwnChoice }
