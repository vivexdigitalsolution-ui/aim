// Japan car file rules.   node tests/japan.test.mjs
import { pipelineSteps, STEP_TASKS, pipelineOf, dealerCarPrice, depositJpy, dealerBill, carMaxBidJpy, carCosts, exportEstimate, netCostJpy, pickRate, cifGuide, carResult, setFeeTable, agentFeeJpy, typedCif, maxBidJpy, landedMyr, cashBucket, cashTotals, shipDate, isStockFree } from '../packages/core/src/index.ts'

let fails = 0
const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++ }
const f = { result: 'bidding', deposit_jpy: 100000, closed_at: null }
ok(pipelineOf(f, []).now === 'bidding', 'a new order: bidding first')
ok(pipelineOf({ ...f, result: 'won' }, []).now === 'invoice', 'won: the invoice next')
ok(pipelineOf({ ...f, result: 'won' }, [], ['invoice']).now === 'deposit', 'invoice sent: the deposit next')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid'], ['invoice']).now === 'port', 'deposit in: the car goes to the port')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid', 'at_port'], ['invoice']).now === 'shipment', 'at port: book the shipment')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid', 'at_port'], ['invoice', 'shipment']).now === 'documents', 'booked: prepare the documents')
const all = ['deposit_paid', 'at_port', 'shipped', 'paid', 'documents_sent', 'arrived']
ok(pipelineOf({ ...f, result: 'won' }, all, ['invoice', 'shipment', 'documents']).now === 'closed', 'everything done: ready to close')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid', 'at_port', 'shipped'], ['invoice', 'shipment', 'documents']).now === 'balance', 'shipped: the balance is next')
ok(pipelineOf({ ...f, result: 'won' }, ['deposit_paid', 'at_port', 'shipped', 'paid'], ['invoice', 'shipment', 'documents']).now === 'originals', 'balance in: send the originals')
ok(pipelineOf({ ...f, result: 'lost' }, []).now === null && pipelineOf({ ...f, result: 'cancelled' }, []).now === null, 'lost or cancelled: nowhere to go')
ok(pipelineOf({ ...f, result: 'won', closed_at: '2026-12-05' }, []).now === null, 'closed')
ok(pipelineOf({ ...f, result: 'won', deposit_jpy: 0 }, [], ['invoice']).now === 'port', 'no deposit asked: the deposit point is done')
// a car that came back: the new round starts at the shipment booking, everything before counts as done
ok(pipelineOf({ ...f, result: 'won', round_start: 'shipment' }, [], []).now === 'shipment', 'a new round starts where it was sent')
ok(pipelineOf({ ...f, result: 'won', round_start: 'bidding' }, [], []).now === 'bidding' || pipelineOf({ ...f, result: 'won', round_start: 'bidding' }, [], []).now === 'invoice', 'a round back to auction')
const d = { result: 'won', offer_jpy: 5700000, deal_basis: 'bid_plus_fixed', sees_won_price: false, won_price_jpy: 4915000 }
ok(dealerCarPrice(d).priceJpy === 5700000 && !dealerCarPrice(d).cifIncluded, 'price not shown: their offer, CIF on top')
ok(dealerCarPrice({ ...d, deal_basis: 'cif' }).cifIncluded, 'an offer that includes CIF')
const shown = dealerCarPrice({ ...d, sees_won_price: true, deal_basis: 'cif' })
ok(shown.priceJpy === 4915000 && !shown.cifIncluded, 'price shown: winning price, CIF on top')
ok(dealerCarPrice({ ...d, won_price_jpy: 5800000 }).overOffer, 'won above the offer is flagged')
ok(dealerCarPrice({ ...d, result: 'bidding' }) === null, 'not won: no price yet')
ok(depositJpy('percent', 20, 5700000) === 1140000 && depositJpy('fixed', 500000, null) === 500000, 'deposit: percent or fixed')
ok(depositJpy('percent', 20, null) === null && depositJpy('percent', 120, 1000) === null && depositJpy('fixed', null, 1) === null, 'deposit: nothing to work out')
const m = { ...d, cif_charge_jpy: 350000, inland_charge_jpy: 50000, body_markup_jpy: 100000, body_on_top: false, giveback_jpy: 0 }
ok(dealerBill(m).totalJpy === 6100000 && dealerBill(m).bodyJpy === 0, 'bill, price hidden: offer + CIF + inland; the mark-up is inside the offer')
ok(dealerBill({ ...m, deal_basis: 'cif' }).totalJpy === 5700000, 'bill, offer including CIF: the offer is everything')
ok(dealerBill({ ...m, sees_won_price: true }).totalJpy === 5315000, 'bill, price shown: winning price + CIF + inland, mark-up off')
ok(dealerBill({ ...m, sees_won_price: true, body_on_top: true, giveback_jpy: 15000 }).totalJpy === 5400000, 'mark-up switched on, discount off')
ok(dealerBill({ ...m, cif_charge_jpy: null }).totalJpy === null && dealerBill({ ...m, cif_charge_jpy: null }).cifMissing, 'no CIF set: no total')
ok(dealerBill({ ...m, result: 'bidding' }).totalJpy === 6100000 && dealerBill({ ...m, result: 'bidding', sees_won_price: true }).totalJpy === null, 'before winning only a hidden-price deal has a total')
ok(carMaxBidJpy(m) === 5600000, 'most to bid, hidden: offer less our mark-up')
ok(carMaxBidJpy({ ...m, deal_basis: 'cif' }) === 5200000, 'including CIF: CIF and inland come out too')
ok(carMaxBidJpy({ ...m, sees_won_price: true }) === 5700000 && carMaxBidJpy({ ...m, sees_won_price: true, body_on_top: true }) === 5600000, 'shown: the mark-up only when charged')
ok(carMaxBidJpy({ ...m, deal_basis: 'cif', cif_charge_jpy: null }) === null && carMaxBidJpy({ ...m, offer_jpy: 5702000, body_markup_jpy: 0 }) === 5700000, 'unknown CIF: nothing; rounded to ¥5,000')
const line = (amountJpy, refundableJpy = 0, refundStatus = 'waiting', confirmed = true) => ({ amountJpy, refundableJpy, refundStatus, confirmed })
let k = carCosts(4915000, [line(25000), line(491500, 491500), line(12000, 12000, 'returned'), line(8000, 8000, 'lost', false)])
ok(k.costJpy === 4915000 + 25000 + 8000 && k.waitingJpy === 491500 && k.returnedJpy === 12000 && k.lostJpy === 8000 && k.estimates === 1, 'refunds are not cost unless they will not return')
ok(carCosts(100, [line(50, 30)]).costJpy === 120, 'only the part that comes back is left out')
ok(netCostJpy(100, [{ amountJpy: 50, refundableJpy: 50, lost: true }]) === 150, 'Order costing counts a lost refund too')
const R = (item_key, amount_jpy, party = null, venue = null, port = null, valid_from = '2026-01-01') => ({ item_key, amount_jpy, party, venue, port, valid_from })
const rates = [R('land_transport', 20000, 'Alpha', 'USS Tokyo', 'Yokohama'), R('port_charges', 30000, 'Alpha', null, 'Yokohama'), R('land_transport', 15000, 'Beta', 'USS Tokyo'), R('port_charges', 28000, 'Beta'),
  R('land_transport', 1000, 'Gamma'), R('auction_fee', 25000, null, 'USS Tokyo'), R('auction_fee', 18000), R('relisting', 12000, null, 'USS Tokyo'), R('ocean_freight', 200000, null, null, 'Yokohama'), R('ocean_freight', 150000, null, null, 'Nagoya'), R('insurance', 14000)]
let q = exportEstimate(rates, 'uss tokyo', 'yokohama', '2026-12-05')
ok(q.companies.map((c) => c.party).join() === 'Beta,Alpha,Gamma' && q.companies[0].totalJpy === 43000 && !q.companies[2].complete, 'logistics companies side by side, cheapest complete one first')
ok(q.fees.auction_fee === 25000 && q.fees.ocean_freight === 200000 && q.relistingJpy === 12000 && q.totalJpy === 43000 + 25000 + 200000 + 14000, 'total without relisting')
ok(q.missing.join() === 'deregistration,inspection_attendance', 'what has no rate yet is named')
ok(pickRate(rates, 'ocean_freight', null, '2026-12-05') === null, 'a rate for one port is not used when no port is chosen')
const guide = [{ from_jpy: 0, to_jpy: 5000000, mode: 'fixed', value: 250000 }, { from_jpy: 5000000, to_jpy: null, mode: 'percent', value: 5 }, { from_jpy: 0, to_jpy: 1000, mode: 'fixed', value: 1, active: false }]
ok(cifGuide(guide, 4999999).jpy === 250000 && cifGuide(guide, 500).jpy === 250000, 'CIF guideline: the active band for the price')
ok(cifGuide(guide, 6000000).jpy === 300000 && cifGuide(guide, 6000000).pct === 5, 'CIF guideline: a percentage band')
ok(cifGuide(guide, null) === null && cifGuide([], 100) === null, 'no price or no table: no guideline')
const won = { result: 'won', offer_jpy: 5000000, deal_basis: 'bid_plus_fixed', sees_won_price: false, won_price_jpy: 4500000, cif_charge_jpy: 350000, inland_charge_jpy: 50000 }
const cost = [{ amountJpy: 200000, refundableJpy: 0, refundStatus: 'waiting', confirmed: true }, { amountJpy: 450000, refundableJpy: 450000, refundStatus: 'waiting', confirmed: false }]
let res = carResult(won, cost, null, 46000)
ok(res.receivedJpy === 5400000 && res.costJpy === 4700000 && res.marginJpy === 700000 && res.finalJpy === 654000, 'a car: margin, then after commission ' + JSON.stringify(res))
ok(carResult(won, cost, { total: 5300000, status: 'open' }, null).marginJpy === 600000 && carResult(won, cost, { total: 5300000, status: 'open' }, null).finalJpy === null, 'the invoice wins; no commission known: no final figure')
ok(carResult(won, cost, { total: 1, status: 'cancelled' }, 0).receivedJpy === 5400000, 'a cancelled invoice is ignored')
ok(carResult({ ...won, cif_charge_jpy: null }, cost, null, 5).finalJpy === null, 'CIF unknown: margin unknown')
const std = [{ upTo: 5000000, fee: 250000 }, { upTo: 14000000, fee: 300000 }, { upTo: null, fee: 5, pct: true }]
setFeeTable({ tiers: std, extraJpy: 50000, onePriceJpy: 50000, confirmedJpy: 300000 })
ok(agentFeeJpy(3000000) === 300000 && agentFeeJpy(6000000) === 300000, 'estimate: the confirmed CIF takes the place of the amount and the Free extra')
ok(agentFeeJpy(20000000) === 1050000, 'estimate: a percentage band stays with the table')
ok(agentFeeJpy(3000000, undefined, true) === 350000, 'estimate: a One Price car keeps its extra')
ok(agentFeeJpy(3000000, typedCif(180000)) === 180000 && agentFeeJpy(3000000, typedCif(0), true) === 0 && typedCif(null) === undefined && typedCif(-1) === undefined, 'estimate: a typed CIF is exactly what is typed')
setFeeTable({ tiers: std, extraJpy: 50000, onePriceJpy: 50000 })
ok(agentFeeJpy(3000000) === 300000 && agentFeeJpy(6000000) === 350000, 'estimate: nothing confirmed, as before')
const costs = { rate: 0.03, dutyMyr: 1000, reconMyr: 0, portMyr: 0, inlandMyr: 0, apFeeMyr: 0 }
ok(landedMyr(1000000, { ...costs, agentTiers: typedCif(100000) }) === 34000 && maxBidJpy({ sellMyr: 100000, targetPct: 0, ...costs, agentTiers: typedCif(0) }) > maxBidJpy({ sellMyr: 100000, targetPct: 0, ...costs }), 'a typed CIF counts in the landed price and the highest price')
setFeeTable(null)
const today = '2026-12-05'      // a Saturday
const row = (due, paid_on = null, dir = 'out', amount = 100) => ({ kind: 'cost', dir, amount, due, paid_on })
ok(['overdue', 'week', 'week', 'next', 'next', 'later', 'nodate', 'paid'].join() === [row('2026-12-04'), row('2026-12-05'), row('2026-12-06'), row('2026-12-07'), row('2026-12-13'), row('2026-12-14'), row(null), row('2026-01-01', '2026-12-01')].map((r) => cashBucket(r, today)).join(), 'cash: weeks run Monday to Sunday')
ok(cashBucket(row('2026-12-13'), '2026-12-06') === 'next' && cashBucket(row('2026-12-06'), '2026-12-06') === 'week', 'cash: on a Sunday this week ends that day')
const tt = cashTotals([row('2026-12-04', null, 'in', 5), row('2026-12-05', null, 'in', 7), row('2027-01-04', null, 'out', 11), row('2027-01-05', null, 'out', 13), row(null, null, 'out', 17), row('2026-12-06', '2026-12-05', 'out', 19)], today)
ok(JSON.stringify(tt) === JSON.stringify({ in30: 7, out30: 11, overdue: 1, overdueIn: 5, overdueOut: 0, noDateIn: 0, noDateOut: 17 }), 'cash: 30 days, overdue apart, no date apart, paid left out ' + JSON.stringify(tt))
ok(shipDate('2027-01-01', true) === 'January 2027' && shipDate('2027-01-04', false) === '4 Jan 2027' && shipDate(null, false) === null, 'shipment date: exact or month only')
// PAW-J stock: no dealer, so no deposit or balance to wait for
const stockCar = { source: 'stock', offer_jpy: null, result: 'won', deposit_jpy: null, closed_at: null }
ok(isStockFree(stockCar) && !isStockFree({ ...stockCar, offer_jpy: 5000000 }) && !isStockFree({ ...stockCar, source: 'whatsapp' }), 'stock: only PAW-J stock without a dealer price')
ok(pipelineOf(stockCar, []).now === 'sold' && pipelineOf(stockCar, []).steps.includes('sold'), 'stock: the next point is "sold to buyer", before the invoice')
ok(pipelineOf({ ...stockCar, offer_jpy: 5000000 }, []).now === 'invoice' && pipelineOf({ ...stockCar, source: 'whatsapp', was_stock: true }, []).steps.includes('sold') && !pipelineOf({ ...stockCar, source: 'whatsapp' }, []).steps.includes('sold'), 'a sold stock car carries on as a normal order, and keeps its "sold" point')
ok(pipelineSteps({ source: 'whatsapp' }).length === 13 && pipelineSteps({ source: 'stock' }).length === 14 && Object.keys(STEP_TASKS).every((k) => STEP_TASKS[k].length > 0), 'every point has its tasks')
console.log(fails ? `\n${fails} FAILED` : '\nALL PASSED')
process.exit(fails ? 1 : 0)
