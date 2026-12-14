// Copies what is still in Supabase Storage to Cloudflare R2 (same name, with the old bucket's name in front), then reads each copy back and compares it.
// Copies only: nothing is deleted or changed in Supabase. Safe to run again (it copies again).
//   node move-from-supabase.mjs            list what would be copied
//   node move-from-supabase.mjs --write    copy (needs `npx wrangler login` once; the keys come from ../scraper/.env)
import { execSync } from 'node:child_process'
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = fileURLToPath(new URL('.', import.meta.url))
const env = Object.fromEntries(readFileSync(join(here, '../scraper/.env'), 'utf8').split(/\r?\n/).map((l) => /^([A-Z0-9_]+)=(.*)$/.exec(l)).filter(Boolean).map((m) => [m[1], m[2].trim().replace(/^["']|["']$/g, '')]))
const URL_ = env.SUPABASE_URL, KEY = env.SUPABASE_SERVICE_KEY
if (!URL_ || !KEY) { console.log('SUPABASE_URL or SUPABASE_SERVICE_KEY is missing in services/scraper/.env'); process.exit(1) }
const api = (path, o = {}) => fetch(URL_ + '/storage/v1/' + path, { ...o, headers: { apikey: KEY, authorization: 'Bearer ' + KEY, 'content-type': 'application/json' } })

async function list(bucket, prefix = '') {
  const res = await api('object/list/' + bucket, { method: 'POST', body: JSON.stringify({ prefix, limit: 1000 }) })
  if (!res.ok) { if (res.status === 400 || res.status === 404) return []; throw new Error(`cannot list ${bucket}: ${res.status} ${await res.text()}`) }
  const out = []
  for (const x of await res.json()) {
    const name = prefix ? prefix + '/' + x.name : x.name
    if (x.id) out.push({ bucket, name, type: x.metadata?.mimetype || 'application/octet-stream' })
    else out.push(...await list(bucket, name))
  }
  return out
}

const files = []
for (const b of ['order-files', 'introducer-ids', 'stock-cars', 'car-files']) files.push(...await list(b))
console.log(`${files.length} file(s) in Supabase Storage`)
if (!process.argv.includes('--write')) { for (const f of files) console.log(' -', f.bucket + '/' + f.name); process.exit(0) }

const dir = mkdtempSync(join(tmpdir(), 'r2move-'))
let done = 0, failed = 0
for (const f of files) {
  const key = f.bucket + '/' + f.name
  try {
    if (!/^[A-Za-z0-9._\/-]+$/.test(key) || !/^[a-z]+\/[a-z0-9.+-]+$/i.test(f.type)) throw new Error('unexpected characters in the name or type: move it by hand')
    const res = await api(`object/${f.bucket}/${f.name}`)
    if (!res.ok) throw new Error('download ' + res.status)
    const body = Buffer.from(await res.arrayBuffer()), from = join(dir, 'from'), back = join(dir, 'back')
    writeFileSync(from, body)
    const wr = (cmd) => execSync(`npx --no-install wrangler r2 object ${cmd} --remote`, { cwd: here, stdio: ['ignore', 'pipe', 'pipe'] })
    wr(`put "paw-j-cost-files/${key}" --file "${from}" --content-type "${f.type}"`)
    wr(`get "paw-j-cost-files/${key}" --file "${back}"`)
    if (!body.equals(readFileSync(back))) throw new Error('the copy in R2 is not the same')
    done++; console.log(`OK     ${key} (${body.length} bytes)`)
  } catch (e) { failed++; console.log(`FAILED ${key}: ${String(e.stderr || e.message).trim().slice(-300)}`) }
}
rmSync(dir, { recursive: true, force: true })      // the files are private: keep no copy on this PC
console.log(`copied and checked ${done}, failed ${failed}`)
process.exitCode = failed ? 1 : 0
