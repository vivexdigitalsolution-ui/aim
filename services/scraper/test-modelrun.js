'use strict'
const { runModel, isNetwork, stopText } = require('./lib/modelrun')
let fails = 0
const ok = (name, c) => { console.log((c ? 'PASS ' : 'FAIL ') + name); if (!c) fails++ }
const quiet = { log: () => {}, wait: async () => {}, netWaits: [1, 1, 1], listWait: 1 }
;(async () => {
  ok('network messages are recognised', ['read ECONNRESET', 'TypeError: fetch failed', 'getaddrinfo ENOTFOUND x', 'net::ERR_INTERNET_DISCONNECTED'].every(isNetwork))
  ok('other messages are not network', !isNetwork('the site menu (linkOpen) was not found: signed out?') && !isNetwork('Timeout 30000ms exceeded'))

  let c = { failed: 0 }, t = {}
  ok('a complete model is ok', (await runModel({ run: async () => true, target: t, counters: c, ...quiet })).why === 'ok')

  c = { failed: 0 }; t = {}; let n = 0
  let r = await runModel({ run: async () => { if (n++ === 0) { t.outcome = 'incomplete'; return false } return true }, target: t, counters: c, ...quiet })
  ok('a list that changed is read again once and then ok', r.why === 'ok' && n === 2)

  c = { failed: 0 }; t = {}; n = 0
  r = await runModel({ run: async () => { n++; t.outcome = 'incomplete'; return false }, target: t, counters: c, ...quiet })
  ok('a list that keeps changing is incomplete after 2 reads, not failed', r.why === 'incomplete' && n === 2 && c.failed === 0)

  c = { failed: 0 }; t = {}; n = 0
  r = await runModel({ run: async () => { if (n++ < 2) throw new Error('read ECONNRESET'); return true }, target: t, counters: c, ...quiet })
  ok('a network error is waited out and the model then finishes', r.why === 'ok' && n === 3 && c.failed === 0)

  c = { failed: 0 }; t = {}; n = 0
  r = await runModel({ run: async () => { n++; throw new Error('fetch failed') }, target: t, counters: c, ...quiet })
  ok('a network that stays down gives network after 4 reads', r.why === 'network' && n === 4 && c.failed === 1)

  c = { failed: 0 }; t = {}; n = 0
  r = await runModel({ run: async () => { n++; c.failed++; t.network = true; return false }, target: t, counters: c, ...quiet })
  ok('a save that failed on the network is retried, counted once', r.why === 'network' && n === 4 && c.failed === 1)

  c = { failed: 0 }; t = {}; n = 0
  r = await runModel({ run: async () => { n++; throw new Error('the site menu (linkOpen) was not found') }, target: t, counters: c, ...quiet })
  ok('another error is failed at once, no retry', r.why === 'failed' && n === 1 && c.failed === 1)

  ok('the stop text names the network or the sign-in', /network/.test(stopText('network', 'ASNET')) && /ASNET sign-in/.test(stopText('failed', 'ASNET')))
  console.log(fails ? `\n${fails} FAILED` : '\nALL PASSED'); process.exit(fails ? 1 : 0)
})()
