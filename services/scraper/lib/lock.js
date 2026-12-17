'use strict'

/**
 * lib/lock.js — claim one scrape target at a time, so two PCs never scrape the same one.
 * Available = not locked (or the lock went stale) AND not already completed today (or, with minDays, not run recently).
 */

const supabase     = require('./db')
const config       = require('./config')
// Who holds a lock. Every run gets its OWN id: the PC's name (INSTANCE_ID in .env, else the host name) plus a random tag. A copied .env gives
// two PCs the same name, and with the same id a PC could not tell its own locks from the other PC's (touch, release, complete). LOCK_NO_SUFFIX=1 (tests) keeps the plain name.
const INSTANCE_ID  = (process.env.INSTANCE_ID || require('os').hostname()) + (process.env.LOCK_NO_SUFFIX === '1' ? '' : '#' + require('crypto').randomBytes(2).toString('hex'))
const LOCK_TIMEOUT = parseInt(process.env.LOCK_TIMEOUT_MIN || '120', 10)
const PAGE_SIZE    = 1000      // Supabase's default maximum rows per request

/**
 * @param {'bid'|'history'|'one_price'} lotType
 * @param {number|null} minDays  null = skip targets completed today. A number picks by LAST RUN date instead:
 *   0 = only targets that never ran; N = never ran, or last ran N or more days ago.
 * @param {Set<string>|null} skipIds  targets that already failed in this run (not offered again)
 * @param {Iterable<string>|null} onlyModels  "maker|car" keys: claim only these models, even if done today
 * @param {'uss'|'asnet'} source  whose targets: USS (default) or ASNET. The USS-only rules (skip-brand list, offer list) do not apply to ASNET.
 */
async function claimTarget(lotType, minDays = null, skipIds = null, onlyModels = null, source = 'uss') {
  if (!['bid', 'history', 'one_price'].includes(lotType)) throw new Error(`claimTarget: lotType must be 'bid', 'history' or 'one_price', got: ${lotType}`)

  const now        = new Date()
  const staleTime  = new Date(now.getTime() - LOCK_TIMEOUT * 60 * 1000).toISOString()
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).toISOString()

  // Supabase returns at most 1000 rows per query, so read the targets page by page: a single query would silently drop
  // every target after the 1000th (they would never be claimed, and never scraped).
  const all = []
  for (let from = 0; ; from += PAGE_SIZE) {
    const { data, error } = await supabase
      .from('scrape_targets').select('*')
      .eq('enabled', true).eq('lot_type', lotType).eq('source', source)
      .order('priority', { ascending: true }).order('id', { ascending: true })
      .range(from, from + PAGE_SIZE - 1)
    if (error) { console.log(`[LOCK] fetch error: ${error.message}`); return null }
    all.push(...(data || []))
    if (!data || data.length < PAGE_SIZE) break
  }
  if (all.length === 0) return null

  // offer mode (offer.js): only the models of the offer report, whatever the skip list or today's runs say
  const isUss = source === 'uss'
  let offerSet = onlyModels ? new Set(onlyModels) : null      // onlyModels: "maker|car" keys (the photo repair of a combined run)
  if (!offerSet && isUss && config.offerOnly) {
    if (process.env.OFFER_MODELS) offerSet = new Set(process.env.OFFER_MODELS.split(',').filter(Boolean))      // offer.js --new: just these models
    else {
      const { data: om } = await supabase.from('offer_models').select('maker_code,car_code')
      offerSet = new Set((om || []).map((m) => m.maker_code + '|' + m.car_code))
    }
  }

  // --model / --brand (scrape.js): only the models whose name contains this text; runs even if done today and ignores the skip-brand list
  const norm = (x) => String(x || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
  const wantModel = norm(process.env.FILTER_MODEL), wantBrand = norm(process.env.FILTER_BRAND), modelSel = !!(wantModel || wantBrand)
  const dueCutoff = minDays == null ? null : new Date(now.getTime() - minDays * 86400000).toISOString()
  const candidates = all.filter((t) => {
    if (process.env.FILTER_MAKER_CODE && t.maker_code !== process.env.FILTER_MAKER_CODE) return false
    if (process.env.FILTER_CAR_CODE && t.car_code !== process.env.FILTER_CAR_CODE) return false
    if (skipIds && skipIds.has(t.id)) return false
    if (wantModel && !norm(t.model_name).includes(wantModel)) return false
    if (wantBrand && !norm(t.brand_name).includes(wantBrand)) return false
    if (offerSet) { if (!offerSet.has(t.maker_code + '|' + t.car_code)) return false }
    else if (isUss && !modelSel && config.skipBrandCodes.has(String(t.maker_code).toUpperCase())) return false     // brands we never scrape (.env SKIP_BRAND_CODES)
    if (minDays == null) {
      if (!offerSet && !modelSel && t.completed_at && t.completed_at >= (process.env.SKIP_DONE_SINCE || todayStart)) return false      // daily.js: done since THIS run began (a run passes midnight)
    } else {
      const neverRan = !t.last_run_at && !t.run_count
      if (!(minDays === 0 ? neverRan : (neverRan || (t.last_run_at && t.last_run_at <= dueCutoff)))) return false
    }
    return !t.locked_by || (t.locked_at && t.locked_at < staleTime)
  })
  if (candidates.length === 0) return null

  // by priority (smaller first: the main models), then never-run targets, then the one that has waited the longest, so a run with a time limit rotates through them all
  const last = (t) => t.last_run_at || ''
  candidates.sort((a, b) => {
    if (a.priority !== b.priority) return a.priority - b.priority
    const an = !a.run_count && !a.last_run_at, bn = !b.run_count && !b.last_run_at
    if (an !== bn) return an ? -1 : 1
    return last(a) !== last(b) ? (last(a) < last(b) ? -1 : 1) : (a.id < b.id ? -1 : 1)
  })

  for (const c of candidates) {
    const stale = c.locked_at && c.locked_at < staleTime
    let q = supabase.from('scrape_targets')
      .update({ locked_by: INSTANCE_ID, locked_at: now.toISOString(), completed_at: null })
      .eq('id', c.id)
    q = stale ? q.lt('locked_at', staleTime) : q.is('locked_by', null)
    // the list above was read a moment ago: another PC may have claimed, finished and marked this model done since. Only take it if it still is as we saw it.
    q = c.completed_at ? q.eq('completed_at', c.completed_at) : q.is('completed_at', null)
    const { data: claimed, error: claimErr } = await q.select().single()
    if (claimErr || !claimed) continue          // another PC got it first
    if (stale) console.log(`[LOCK] Reclaimed stale lock on "${claimed.label}" (was: ${c.locked_by})`)
    return claimed
  }
  return null
}

async function releaseTarget(targetId) {
  const { error } = await supabase.from('scrape_targets')
    .update({ locked_by: null, locked_at: null }).eq('id', targetId).eq('locked_by', INSTANCE_ID)
  if (error) console.log(`[LOCK] release error: ${error.message}`)
}

async function completeTarget(targetId, runId) {
  const now = new Date().toISOString()
  const { data: cur } = await supabase.from('scrape_targets').select('run_count').eq('id', targetId).single()
  const { error } = await supabase.from('scrape_targets').update({
    locked_by: null, locked_at: null, completed_at: now, last_run_at: now, last_run_id: runId || null, run_count: (cur?.run_count || 0) + 1,
  }).eq('id', targetId)
  if (error) console.log(`[LOCK] complete error: ${error.message}`)
}

/**
 * Keeps our lock on a target alive while a long job runs on it (a lock not touched for LOCK_TIMEOUT_MIN minutes counts as stale and another PC may take it).
 * @returns {Promise<boolean>} false when the lock is no longer ours (another PC took it): stop working on the target
 */
async function touchTarget(targetId) {
  const { data, error } = await supabase.from('scrape_targets')
    .update({ locked_at: new Date().toISOString() }).eq('id', targetId).eq('locked_by', INSTANCE_ID).select('id')
  if (error) return true      // a network hiccup is not proof that the lock is lost: the next touch tells
  return !!(data && data.length)
}

module.exports = { claimTarget, releaseTarget, completeTarget, touchTarget, INSTANCE_ID }
