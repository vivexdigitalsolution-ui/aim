// The web part of the "billplz" function. It is joined with signature.ts and billplz.ts by scripts/bundle-billplz.mjs into ONE file
// (supabase/functions/billplz/index.ts), because the Supabase dashboard can only deploy a single file.
// Three jobs, chosen by the request:
//   POST ?hook=1                     Billplz tells us a bill changed (signed; no login).
//   POST {action:'checkout', ...}    a signed-in dealer starts paying.
//   POST {action:'check', bill_id}   the dealer comes back and we ask Billplz whether it was paid.
// Deploy with "Verify JWT" OFF (Billplz sends no login; the other two jobs check the dealer's login themselves).

const cors = (origin: string) => ({
  'Access-Control-Allow-Origin': RETURN_ORIGINS.includes(origin) ? origin : RETURN_ORIGINS[0]!,
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS', Vary: 'Origin',
})

Deno.serve(async (req) => {
  const origin = req.headers.get('Origin') || ''
  const reply = (status: number, body: Record<string, unknown>) => new Response(JSON.stringify(body), { status, headers: { ...cors(origin), 'Content-Type': 'application/json' } })
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors(origin) })
  if (req.method !== 'POST') return new Response('POST only', { status: 405 })
  const url = Deno.env.get('SUPABASE_URL')!
  const env = (n: string) => Deno.env.get(n)
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } }) as any

  // ── Billplz calling us ──
  if (new URL(req.url).searchParams.get('hook') === '1') {
    try {
      const type = req.headers.get('content-type') || ''
      const params: Record<string, string> = {}
      if (type.includes('json')) { const j = await req.json(); for (const [k, v] of Object.entries(j || {})) if (typeof v !== 'object') params[k] = String(v ?? '') }
      else { const t = await req.text(); for (const [k, v] of new URLSearchParams(t)) params[k] = v }
      const r = await handleCallback({ admin, fetchFn: fetch as any, env, params })
      return new Response(r.text, { status: r.status })
    } catch (_e) {
      return new Response('error', { status: 500 })
    }
  }

  // ── a dealer calling us ──
  try {
    const caller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') || '' } } })
    const { data: u } = await caller.auth.getUser()
    if (!u?.user) return reply(401, { error: 'Sign in first' })
    const b = await req.json().catch(() => ({}))
    if (b.action === 'checkout') {
      const r = await createCheckout({
        admin, fetchFn: fetch as any, env, userId: u.user.id, plan: String(b.plan || ''), period: String(b.period || ''),
        app: String(b.app || 'aim'), origin, callbackUrl: `${url}/functions/v1/billplz?hook=1`,
      })
      return r.ok ? reply(200, { url: r.url, amount: r.amount }) : reply(r.status, { error: r.error })
    }
    if (b.action === 'check') {
      const billId = String(b.bill_id || '').slice(0, 64)
      if (!billId) return reply(400, { error: 'No bill' })
      const r = await settleBill({ admin, fetchFn: fetch as any, env, billId, source: 'check', ownerId: u.user.id })
      return reply(200, { state: r.state, to: r.to ?? null })
    }
    return reply(400, { error: 'Unknown request' })
  } catch (_e) {
    return reply(500, { error: 'Something went wrong. Please try again or ask us on WhatsApp.' })
  }
})
