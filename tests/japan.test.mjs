// Japan car file rules.   node tests/japan.test.mjs
import { pipelineOf, dealerCarPrice, depositJpy } from '../packages/core/src/index.ts'

let fails = 0
const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++ }
const f = { result: 'bidding', deposit_jpy: 100000, closed_at: null }
ok(pipelineOf(f, []).now === 'deposit', 'a new order waits for its deposit')
ok(pipelineOf(f, ['deposit_paid']).now === 'bidding', 'deposit in: bidding')
ok(pipelineOf({ ...f, deposit_jpy: 0 }, []).now === 'bidding', 'no deposit asked: bidding')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid']).now === 'balance', 'won: the balance next')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid', 'paid', 'deregistered', 'at_port', 'shipped', 'documents_sent']).now === 'closed', 'documents sent: ready to close')
ok(pipelineOf({ ...f, result: 'lost' }, []).now === null && pipelineOf({ ...f, result: 'cancelled' }, []).now === null, 'lost or cancelled: nowhere to go')
ok(pipelineOf({ ...f, result: 'won', closed_at: '2026-12-05' }, []).now === null, 'closed')
const d = { result: 'won', offer_jpy: 5700000, deal_basis: 'bid_plus_fixed', sees_won_price: false, won_price_jpy: 4915000 }
ok(dealerCarPrice(d).priceJpy === 5700000 && !dealerCarPrice(d).cifIncluded, 'price not shown: their offer, CIF on top')
ok(dealerCarPrice({ ...d, deal_basis: 'cif' }).cifIncluded, 'an offer that includes CIF')
const shown = dealerCarPrice({ ...d, sees_won_price: true, deal_basis: 'cif' })
ok(shown.priceJpy === 4915000 && !shown.cifIncluded, 'price shown: winning price, CIF on top')
ok(dealerCarPrice({ ...d, won_price_jpy: 5800000 }).overOffer, 'won above the offer is flagged')
ok(dealerCarPrice({ ...d, result: 'bidding' }) === null, 'not won: no price yet')
ok(depositJpy('percent', 20, 5700000) === 1140000 && depositJpy('fixed', 500000, null) === 500000, 'deposit: percent or fixed')
ok(depositJpy('percent', 20, null) === null && depositJpy('percent', 120, 1000) === null && depositJpy('fixed', null, 1) === null, 'deposit: nothing to work out')
console.log(fails ? `\n${fails} FAILED` : '\nALL PASSED')
process.exit(fails ? 1 : 0)
