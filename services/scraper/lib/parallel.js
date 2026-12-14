'use strict'

/**
 * lib/parallel.js — reads several cars at the same time. The number of Claude calls, and what each costs, is the same as one at a time.
 *
 *   - The FIRST Claude reading goes alone. The long instructions are then in Claude's prompt cache and the others read them from there;
 *     started together, each would pay to put them in the cache.
 *   - "Too fast" (429) or "overloaded" (529) answers are waited out and the same car is tried again. A refused request is not charged.
 */

const BUSY = /rate[_ ]limit|overloaded|too many requests/i
const isBusy = (e) => e?.status === 429 || e?.status === 529 || BUSY.test(String(e?.message || ''))

/** runs work(); when Claude says it is too busy, waits (30 s, then 60 s, then 90 s) and tries again */
/** Claude cannot be used at all (no credit, key rejected, own cap reached): stop at once, every other car would fail the same way */
const cannotUse = (message) => /token cap|not set up|credit balance is too low|authentication_error|invalid x-api-key|permission_error/i.test(String(message || ''))

async function patiently(work, { tries = 4, wait = 30000, log = console.log, stopped = () => false } = {}) {
  for (let attempt = 1; ; attempt++) {
    try { return await work() }
    catch (e) {
      if (!isBusy(e) || attempt >= tries || stopped()) throw e
      log(`  Claude is busy (too many requests): waiting ${(wait * attempt) / 1000} s. If this keeps coming, run with --parallel 3`)
      await new Promise((done) => setTimeout(done, wait * attempt))
    }
  }
}

/**
 * @param {Array} items
 * @param {(item:any) => Promise<any>} one     handles one item and never throws; it returns { alone: true } while no Claude reading has been made yet
 * @param {object} o
 * @param {number} o.parallel
 * @param {() => boolean} o.stopped            true: start nothing more
 */
async function runPool(items, one, { parallel, stopped = () => false }) {
  let next = 0
  // one at a time until the first real reading is done
  while (next < items.length && !stopped()) {
    const result = await one(items[next++])
    if (!result?.alone) break
  }
  const worker = async () => { while (next < items.length && !stopped()) await one(items[next++]) }
  await Promise.all(Array.from({ length: Math.max(1, parallel) }, worker))
}

module.exports = { cannotUse, runPool, patiently, isBusy }
