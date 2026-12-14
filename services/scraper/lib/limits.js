'use strict'

/**
 * How long the daily run may spend on each part of the scrape (hours; 0 = no limit).
 * USS shows the most cars from Saturday night to Monday night (bidding starts on Tuesday), so a run that STARTS on
 * Saturday, Sunday or Monday (Malaysia time) gives One price much longer and History much shorter.
 * .env: SCRAPE_MAX_HOURS_BID / _HISTORY / _ONE_PRICE, on those days _HISTORY_BIG / _ONE_PRICE_BIG, and SCRAPE_BIG_DAYS (Sat,Sun,Mon).
 */
function scrapeLimits(at = new Date(), env = process.env) {
  const day = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kuala_Lumpur', weekday: 'short' }).format(at)
  const big = (env.SCRAPE_BIG_DAYS || 'Sat,Sun,Mon').toLowerCase().split(',').map((d) => d.trim().slice(0, 3)).includes(day.toLowerCase())
  return {
    big,
    day,
    vars: {
      SCRAPE_MAX_HOURS_BID: env.SCRAPE_MAX_HOURS_BID || '7',
      SCRAPE_MAX_HOURS_HISTORY: (big ? env.SCRAPE_MAX_HOURS_HISTORY_BIG || '0.5' : env.SCRAPE_MAX_HOURS_HISTORY || '2'),
      SCRAPE_MAX_HOURS_ONE_PRICE: (big ? env.SCRAPE_MAX_HOURS_ONE_PRICE_BIG || '12' : env.SCRAPE_MAX_HOURS_ONE_PRICE || '3'),
    },
  }
}

module.exports = { scrapeLimits }
