'use strict'

/**
 * daily.js — the whole daily refresh in one command, in the right order, with a log the staff can see (System status in the app).
 *
 *   node daily.js                    every step
 *   node daily.js --only link,snapshot       just these steps (names below)
 *   node daily.js --skip history     everything except these
 *   node daily.js --day tuesday      the bidding scrape (step scrape) picks that weekday on the USS site and unticks the venues in scrape_day_skips
 *                                    (monday..sunday, today or tomorrow; Japan time). One price and History have no day filter and run as usual.
 *   node daily.js --dry              show the plan, run nothing
 *   node daily.js --scheduled        marks the run as started by Task Scheduler (run-daily.bat does this)
 *
 * Steps (in order)         what it does
 *   scrape     node scrape.js bid,history,one_price   ONE browser session, one login: open cars -> lots + photos, sold prices -> lot_history,
 *                                                     one-price cars -> one_price_lots (the Japanese site last). --only / --skip pick which of
 *                                                     the three (names scrape = bidding, history, oneprice).
 *   enrich     node enrich.js --limit 300 Claude reads the sheets of new cars; docket decision and features (only if scrape worked)
 *   features   node extract-features.js --free   free feature matcher for cars still without features
 *   groups     node docket-groups.js --write   English names for Japanese grades; group dockets on new cars (no Claude)
 *   link       node link-lots.js --write  link every open car to the CarzNexus catalog
 *   snapshot   node market-snapshot.js --write   Malaysian market prices from CarzNexus listings
 *   alerts     node alerts.js --only match,prefs,top5,send   dealers: new cars that fit their buy list; staff: a DRAFT personal list per dealer (nothing is sent until staff press Send); email / WhatsApp copies (the 15-minute job alerts.js --only close,watch,send is separate)
 *   housekeeping  housekeeping()          delete old cars / history, suspend inactive dealers (the app's own daily rule)
 *
 * A failed step does not stop the others, except that enrich is skipped when scrape failed. The run is saved in job_runs
 * (migration 24) and in logs/daily-YYYY-MM-DD.log. Two runs never overlap: a run that is still "running" for under 22 hours blocks a new one.
 */

require('dotenv').config()
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawn } = require('child_process')
const supabase = require('./lib/db')
const { scrapeLimits } = require('./lib/limits')

const has = (n) => process.argv.includes(n)
const arg = (n) => { const i = process.argv.indexOf(n); return i > -1 ? process.argv[i + 1] : null }
const list = (v) => (v ? v.split(',').map((s) => s.trim()).filter(Boolean) : [])
const H = 3600 * 1000

const DAYS = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun', 'today', 'tomorrow']
const DAY = (arg('--day') || '').toLowerCase()
if (has('--day') && !DAYS.includes(DAY)) { console.log('--day needs one of: ' + DAYS.join(', ')); process.exit(1) }

const STEPS = [
  { name: 'scrape', mode: 'bid', timeout: 6 * H },
  { name: 'oneprice', mode: 'one_price', timeout: 4 * H },
  { name: 'photos', mode: 'photos', timeout: 3 * H },
  { name: 'history', mode: 'history', timeout: 3 * H },
  // every car waiting to be read; ENRICH_LIMIT in .env caps the number (and so the Claude cost) of one run
  { name: 'enrich', script: ['enrich.js', '--limit', process.env.ENRICH_LIMIT || '100000'], timeout: 8 * H, needs: 'scrape' },
  { name: 'groups', script: ['docket-groups.js', '--write'], timeout: H },      // English grade names, and the dockets staff chose for a group (free)
  { name: 'features', script: ['extract-features.js', '--free'], timeout: H },
  { name: 'link', script: ['link-lots.js', '--write'], timeout: H },
  { name: 'snapshot', script: ['market-snapshot.js', '--write'], timeout: H },
  { name: 'money', rpc: 'money_reminders', timeout: H },                // payment due soon / late: alerts to dealers and staff (migration 80)
  { name: 'alerts', script: ['alerts.js', '--only', 'match,prefs,top5,send'], timeout: H },
  { name: 'kpi', rpc: 'record_kpi_daily', timeout: H },                 // today's numbers for the dashboard line graphs (migration 50)
  { name: 'housekeeping', rpc: 'housekeeping', timeout: H },
]

const logDir = path.join(__dirname, 'logs')
fs.mkdirSync(logDir, { recursive: true })
// times in the log and on screen are Malaysia time (the database keeps UTC)
const myt = (opt) => new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kuala_Lumpur', ...opt }).format(new Date())
const mytDate = () => myt({ year: 'numeric', month: '2-digit', day: '2-digit' }).split('/').reverse().join('-')
const logFile = path.join(logDir, `daily-${mytDate()}.log`)
const log = (s) => { const line = `[${myt({ hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false })}] ${s}`; console.log(line); fs.appendFileSync(logFile, line + '\n') }

// The scrape stops starting new models after these hours per part, so one run ends before the next day's run; what is left over goes first next time.
// Longer One price on Saturday to Monday (lib/limits.js). SKIP_DONE_SINCE: a model done in this run is not done again after midnight.
const RUN_STARTED = new Date().toISOString()
const LIMITS = scrapeLimits(new Date(RUN_STARTED))
const limitLine = () => `Scrape limits (${LIMITS.day}${LIMITS.big ? ', big USS day' : ''}): bidding ${LIMITS.vars.SCRAPE_MAX_HOURS_BID}h, history ${LIMITS.vars.SCRAPE_MAX_HOURS_HISTORY}h, one price ${LIMITS.vars.SCRAPE_MAX_HOURS_ONE_PRICE}h (0 = no limit)`

function runScript(step) {
  return new Promise((resolve) => {
    const child = spawn(process.execPath, step.script, { cwd: __dirname, env: step.name === 'scrape' ? { ...process.env, ...LIMITS.vars, SKIP_DONE_SINCE: RUN_STARTED } : process.env })
    let tail = ''
    const take = (b) => { const t = b.toString(); fs.appendFileSync(logFile, t); process.stdout.write(t); tail = (tail + t).slice(-4000) }      // also shown live, so you can see where it is
    child.stdout.on('data', take); child.stderr.on('data', take)
    const timer = setTimeout(() => { tail += '\nSTOPPED: took longer than ' + step.timeout / H + ' hours'; child.kill() }, step.timeout)
    child.on('close', (code) => { clearTimeout(timer); resolve({ code, tail }) })
    child.on('error', (e) => { clearTimeout(timer); resolve({ code: 1, tail: e.message }) })
  })
}
const lastLines = (t, n = 6) => t.split(/\r?\n/).map((l) => l.trim()).filter(Boolean).slice(-n).join('\n').slice(0, 1200)

async function main() {
  const only = list(arg('--only')), skip = list(arg('--skip'))
  let plan = STEPS.filter((s) => (!only.length || only.includes(s.name)) && !skip.includes(s.name))
  // the USS scrapes (bidding, history, one price) run in ONE browser session = one login: scrape.js bid,history,one_price [day]
  const uss = plan.filter((s) => s.mode)
  if (uss.length) {
    const modes = uss.map((s) => s.mode)
    const merged = { name: 'scrape', script: ['scrape.js', modes.join(','), ...(DAY && modes.includes('bid') ? [DAY] : [])], timeout: Math.max(uss.reduce((t, s) => t + s.timeout, 0), (Object.values(LIMITS.vars).reduce((t, v) => t + Number(v), 0) + 3) * H) }      // never cut off before the limits are reached
    plan = plan.flatMap((s) => (s === uss[0] ? [merged] : s.mode ? [] : [s]))
  }
  for (const n of [...only, ...skip]) if (!STEPS.some((s) => s.name === n)) { console.log('Unknown step: ' + n + '. Steps: ' + STEPS.map((s) => s.name).join(', ')); process.exit(1) }
  if (has('--dry')) { console.log(limitLine() + '\nPlan:\n' + plan.map((s, i) => `  ${i + 1}. ${s.name}${s.script ? '  (node ' + s.script.join(' ') + ')' : '  (database function)'}`).join('\n')); return }

  // never two runs at once
  const busy = await supabase.from('job_runs').select('id,started_at,host').eq('status', 'running').gt('started_at', new Date(Date.now() - 22 * H).toISOString()).limit(1)
  if (busy.error) { console.error('job_runs is not ready: run supabase/migrations/24_job_runs.sql first. (' + busy.error.message + ')'); process.exit(1) }
  if (busy.data.length) { log(`Another run is still going (started ${busy.data[0].started_at} on ${busy.data[0].host}). Stopping.`); process.exit(2) }

  const ins = await supabase.from('job_runs').insert({ trigger: has('--scheduled') ? 'scheduled' : 'manual', host: os.hostname() }).select('id').single()
  if (ins.error) { console.error(ins.error.message); process.exit(1) }
  const runId = ins.data.id
  const results = []
  const save = (status, done) => supabase.from('job_runs').update({ steps: results, status, ...(done ? { finished_at: new Date().toISOString() } : {}) }).eq('id', runId)

  // Ctrl+C: mark the run as stopped, so the next `node daily.js` is not blocked by a run that is no longer going
  let stopping = false
  const onStop = async () => {
    if (stopping) process.exit(130)
    stopping = true
    log('Stopped with Ctrl+C: marking this run as failed (the scrape finishes its current car first).')
    try { await save('failed', true) } catch {}
    process.exit(130)
  }
  process.on('SIGINT', onStop); process.on('SIGTERM', onStop)

  log(`Daily run started: ${plan.map((s) => s.name).join(' > ')}`)
  if (plan.some((s) => s.name === 'scrape')) log(limitLine())
  for (const step of plan) {
    const dep = step.needs && results.find((r) => r.name === step.needs)
    if (dep && dep.status !== 'ok') { results.push({ name: step.name, status: 'skipped', seconds: 0, note: `skipped: ${step.needs} did not finish` }); log(`- ${step.name}: skipped (${step.needs} failed)`); await save('running'); continue }
    const t0 = Date.now()
    log(`- ${step.name}: running ...`)
    let ok, note
    if (step.rpc) {
      const { data, error } = await supabase.rpc(step.rpc)
      ok = !error; note = error ? error.message : JSON.stringify(data)
    } else {
      const r = await runScript(step); ok = r.code === 0; note = lastLines(r.tail)
    }
    const seconds = Math.round((Date.now() - t0) / 1000)
    results.push({ name: step.name, status: ok ? 'ok' : 'failed', seconds, note })
    log(`- ${step.name}: ${ok ? 'ok' : 'FAILED'} (${seconds}s)`)
    await save('running')
  }
  const failed = results.filter((r) => r.status === 'failed').length
  const status = failed === 0 ? 'ok' : failed === results.filter((r) => r.status !== 'skipped').length ? 'failed' : 'partial'
  await save(status, true)
  log(`Daily run finished: ${status}${failed ? ' (' + failed + ' step' + (failed === 1 ? '' : 's') + ' failed)' : ''}`)
  process.exit(failed ? 1 : 0)
}
main().catch((e) => { console.error(e.message); process.exit(1) })
