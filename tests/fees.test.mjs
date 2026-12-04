// One fee table for every price: the caller's rows, else the signed-in person's table, else the table written in the code.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { agentFeeJpy, offerPricing, setFeeTable, maxBidJpy, marginAtBid } from '../packages/core/src/index.ts'

const CIF = [{ upTo: 5e6, fee: 250000 }, { upTo: 8e6, fee: 300000 }, { upTo: 11e6, fee: 350000 }, { upTo: 14e6, fee: 400000 }, { upTo: null, fee: 5, pct: true }]
const costs = { rate: 0.03, dutyMyr: 1000, reconMyr: 0, portMyr: 0, inlandMyr: 0, apFeeMyr: 0 }

test('without a table the figures in the code are used', () => {
  setFeeTable(null)
  assert.equal(agentFeeJpy(4e6), 250000)
  assert.equal(agentFeeJpy(15e6), 450000)
})

test('the signed-in table is used by every price: 14,000,000 and up is 5%', () => {
  setFeeTable({ tiers: CIF, extraJpy: 0 })
  assert.equal(agentFeeJpy(13999999), 400000)
  assert.equal(agentFeeJpy(14e6), 700000)
  assert.equal(agentFeeJpy(20e6), 1000000)
  assert.equal(offerPricing({ historyJpy: 15e6, ...costs }).agentJpy, 750000)
  assert.equal(marginAtBid({ bodyJpy: 15e6, sellMyr: 600000, ...costs }).landedMyr, Math.round(15e6 * 0.03) + Math.round(750000 * 0.03) + 1000)
  setFeeTable(null)
})

test('a Free dealer pays the extra on top, on a yen band and on a percentage band', () => {
  setFeeTable({ tiers: CIF, extraJpy: 50000 })
  assert.equal(agentFeeJpy(4e6), 300000)
  assert.equal(agentFeeJpy(20e6), 1050000)
  setFeeTable(null)
})

test('a One Price car adds the One Price extra, on top of the Free extra', () => {
  setFeeTable({ tiers: CIF, extraJpy: 50000, onePriceJpy: 50000 })
  assert.equal(offerPricing({ historyJpy: 4e6, ...costs }).agentJpy, 300000)
  assert.equal(offerPricing({ historyJpy: 4e6, ...costs, onePrice: true }).agentJpy, 350000)
  setFeeTable({ tiers: CIF, extraJpy: 0, onePriceJpy: 0 })      // a dealer's own table: nothing of ours added
  assert.equal(offerPricing({ historyJpy: 4e6, ...costs, onePrice: true }).agentJpy, 250000)
  setFeeTable(null)
})

test('rows given by the caller win, and the highest bid follows the same table', () => {
  setFeeTable({ tiers: CIF, extraJpy: 50000 })
  assert.equal(agentFeeJpy(4e6, [{ upTo: null, fee: 100000 }]), 100000)
  const dear = maxBidJpy({ sellMyr: 200000, targetPct: 10, ...costs })
  setFeeTable({ tiers: [{ upTo: null, fee: 1 }], extraJpy: 0 })
  assert.ok(maxBidJpy({ sellMyr: 200000, targetPct: 10, ...costs }) > dear)
  setFeeTable(null)
})

test('an empty table falls back to the figures in the code, still with the extra', () => {
  setFeeTable({ tiers: [], extraJpy: 50000 })
  assert.equal(agentFeeJpy(4e6), 300000)
  setFeeTable(null)
})
