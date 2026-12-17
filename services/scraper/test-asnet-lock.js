'use strict'

// Check that two PCs never claim the same ASNET model, against the real database (claims two targets and lets them go again):   node test-asnet-lock.js
// It starts small child processes with different INSTANCE_ID values, as two PCs would have different host names.
const { execFileSync } = require('child_process')

let fails = 0
const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++ }
const run = (who, code) => {
  const out = execFileSync(process.execPath, ['-e', `const L=require('./lib/lock');(async()=>{${code}})().then(()=>setTimeout(()=>process.exit(0),200))`], { cwd: __dirname, env: { ...process.env, INSTANCE_ID: who, LOCK_NO_SUFFIX: '1' }, encoding: 'utf8' })
  return out.trim().split('\n').pop()
}

const claim = (who) => run(who, `const t=await L.claimTarget('one_price',null,null,null,'asnet');console.log(t?t.id:'none')`)
const touch = (who, id) => run(who, `console.log(String(await L.touchTarget('${id}')))`)
const release = (who, id) => run(who, `await L.releaseTarget('${id}');console.log('released')`)

const a = claim('TEST-PC-A')
const b = claim('TEST-PC-B')
try {
  ok(a !== 'none' && b !== 'none', 'both PCs got a model (' + a + ' / ' + b + ')')
  ok(a !== b, 'the two PCs got DIFFERENT models')
  ok(touch('TEST-PC-A', a) === 'true', 'PC A can keep its own lock alive')
  ok(touch('TEST-PC-B', a) === 'false', "PC B cannot touch PC A's lock (it would learn the lock is not its own)")
} finally {
  if (a !== 'none') release('TEST-PC-A', a)
  if (b !== 'none') release('TEST-PC-B', b)
}
console.log(fails ? `\n${fails} FAILED` : '\nALL PASSED')
process.exit(fails ? 1 : 0)
