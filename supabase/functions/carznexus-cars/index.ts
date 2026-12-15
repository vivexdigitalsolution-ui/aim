// carznexus-cars: the open auction cars for the CarzNexus Dealer Centre ("Japan auction cars").
// Only CarzNexus's own server (its mkt-japan-cars function) calls this, with the shared secret in the x-feed-secret header; nobody signed in to AIM can.
// It reads through the cn_* functions of migration 159 (service key only): car facts, photos, prices in JPY, features, a saved docket's name, sold history.
// Deploy (project: Japan Auction):  supabase functions deploy carznexus-cars --no-verify-jwt
//   and set the secret:             supabase secrets set CARZNEXUS_FEED_SECRET=<a long random text, the same one CarzNexus holds as AIM_FEED_SECRET>
import { createClient } from 'npm:@supabase/supabase-js@2'

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })

function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let d = 0
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return d === 0
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'method_not_allowed' })
  const secret = Deno.env.get('CARZNEXUS_FEED_SECRET') || ''
  const sent = req.headers.get('x-feed-secret') || ''
  if (secret.length < 24 || !same(sent, secret)) return json(401, { error: 'unauthorized' })

  let b: any
  try { b = await req.json() } catch { return json(400, { error: 'invalid_json' }) }
  const fn = ({ cars: 'cn_cars', facets: 'cn_facets', history: 'cn_history', prices: 'cn_prices', history_facets: 'cn_history_facets' } as Record<string, string>)[String(b?.action)]
  if (!fn) return json(400, { error: 'unknown_action' })

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data, error } = await db.rpc(fn, { p: b.params ?? {} })
  if (error) return json(500, { error: 'feed_failed', detail: error.message })
  return json(200, data)
})
