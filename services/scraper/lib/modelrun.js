'use strict'
/**
 * Runs one model of a scraper (ASNET, TC-web) and says WHY it did not finish, so the "3 models in a row" stop only counts real trouble.
 *   ok          the model was read completely
 *   incomplete  the list changed while it was being read (cars bought or listed meanwhile): read again once after a short wait; not a failure
 *   network     the connection to the site, the database or the picture store broke (ECONNRESET, fetch failed ...): wait and read the model again
 *   failed      anything else (signed out, a page that is not there ...)
 * The caller sets target.outcome = 'incomplete' (list not fully read) and target.network = true (a save failed on a network error).
 */
const NETWORK_RE = /ECONNRESET|ETIMEDOUT|ENOTFOUND|EAI_AGAIN|ECONNREFUSED|EPIPE|ENETUNREACH|EHOSTUNREACH|fetch failed|socket hang up|net::ERR_|network|other side closed/i
const isNetwork = (m) => NETWORK_RE.test(String(m || ''))
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

async function runModel({ run, target, counters, log = console.log, wait = sleep, netWaits = [60000, 120000, 300000], listWait = 20000 }) {
  let listTries = 0, netTries = 0
  for (;;) {
    target.outcome = null; target.network = false
    const failedBefore = counters.failed
    let done = false, err = null
    try { done = await run() } catch (e) { err = e; counters.failed++; log('  target failed: ' + e.message) }
    if (done) return { done: true, why: 'ok' }
    if (!err && target.outcome === 'incomplete') {
      if (listTries++ < 1) { log(`  the list changed while it was read: this model is read again in ${Math.round(listWait / 1000)} seconds`); await wait(listWait); continue }
      return { done: false, why: 'incomplete' }
    }
    if (err ? isNetwork(err.message) : target.network === true) {
      if (netTries < netWaits.length) {
        const w = netWaits[netTries++]
        counters.failed = failedBefore      // these failures are being retried: only the last try counts
        log(`  network problem: waiting ${Math.round(w / 1000)} seconds, then this model is read again (try ${netTries} of ${netWaits.length})`)
        await wait(w); continue
      }
      return { done: false, why: 'network' }
    }
    return { done: false, why: 'failed' }
  }
}

/** the text of the "3 models in a row" stop, by what went wrong */
function stopText(why, site) {
  if (why === 'network') return `Stopped: 3 models in a row could not be read because the network kept failing. Check this PC's internet (Wi-Fi or cable, VPN, sleep or power saving) and start again.`
  return `Stopped: 3 models in a row failed, so every other model would fail the same way. Check the ${site} sign-in (is this account open on another PC?) and start again.`
}

module.exports = { runModel, isNetwork, stopText }
