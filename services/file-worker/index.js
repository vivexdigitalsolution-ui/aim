// The private file store: invoices and transfer receipts of costs, and the files of each car (photos, engine number, documents), kept in Cloudflare R2.
// Nothing is public. Every request carries the person's own Supabase sign-in; the database decides whether that person may use that path.
//   /f/costs/<cost id>/<file name>                  staff only            (cost_file_auth)
//   /f/payables/<uuid>/<file name>                 staff only            (pay_file_auth)
//   /f/cars/<JP-0001>/<folder>/<file name>          staff read and write; the dealer of the car reads what staff let them see   (car_file_auth)
//   PUT upload (25 MB at most; PDF or an image)   GET read   DELETE remove
const MAX = 25 * 1024 * 1024
const TYPES = new Set(['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif'])

export default {
  async fetch(request, env) {
    const origin = request.headers.get('origin') || ''
    const allowed = (env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean)
    const cors = allowed.includes(origin)
      ? { 'access-control-allow-origin': origin, 'access-control-allow-headers': 'authorization, content-type', 'access-control-allow-methods': 'GET, PUT, DELETE, OPTIONS', 'access-control-max-age': '86400', vary: 'origin' }
      : { vary: 'origin' }
    const reply = (body, status = 200, extra = {}) => new Response(body, { status, headers: { ...cors, 'x-content-type-options': 'nosniff', ...extra } })

    if (request.method === 'OPTIONS') return reply(null, 204)
    const url = new URL(request.url)
    if (!url.pathname.startsWith('/f/')) return reply('Not found', 404)
    let key
    try { key = decodeURIComponent(url.pathname.slice(3)) } catch { return reply('Bad path', 400) }
    const isCost = /^costs\/[0-9a-f-]{36}\/[A-Za-z0-9._-]{1,120}$/.test(key)
    const isCar = /^cars\/[A-Za-z0-9-]{3,20}\/[a-z0-9-]{1,40}\/[A-Za-z0-9._-]{1,120}$/.test(key)
    const isPay = /^payables\/[0-9a-f-]{36}\/[A-Za-z0-9._-]{1,120}$/.test(key)
    if (!isCost && !isCar && !isPay) return reply('Bad path', 400)

    const auth = request.headers.get('authorization') || ''
    if (!/^Bearer [\w.-]+$/.test(auth)) return reply('Sign in first', 401)
    const write = request.method === 'PUT' || request.method === 'DELETE'
    const ask = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${isCost ? 'cost_file_auth' : isPay ? 'pay_file_auth' : 'car_file_auth'}`, {
      method: 'POST', headers: { apikey: env.SUPABASE_KEY, authorization: auth, 'content-type': 'application/json' },
      body: JSON.stringify(isCost || isPay ? { p_path: key } : { p_path: key, p_write: write }),
    })
    if (!ask.ok || (await ask.json()) !== true) return reply('Not allowed', 403)

    if (request.method === 'PUT') {
      const type = (request.headers.get('content-type') || '').split(';')[0].trim().toLowerCase()
      if (!TYPES.has(type)) return reply('Only a PDF or a picture', 415)
      const len = Number(request.headers.get('content-length') || 0)
      if (!len || len > MAX) return reply('The file is empty or over 25 MB', 413)
      const body = await request.arrayBuffer()
      if (body.byteLength > MAX) return reply('The file is over 25 MB', 413)
      await env.FILES.put(key, body, { httpMetadata: { contentType: type } })
      return reply('{"ok":true}', 200, { 'content-type': 'application/json' })
    }
    if (request.method === 'GET') {
      const obj = await env.FILES.get(key)
      if (!obj) return reply('Not found', 404)
      return reply(obj.body, 200, { 'content-type': obj.httpMetadata?.contentType || 'application/octet-stream', 'cache-control': 'private, no-store', 'content-disposition': 'inline' })
    }
    if (request.method === 'DELETE') { await env.FILES.delete(key); return reply('{"ok":true}', 200, { 'content-type': 'application/json' }) }
    return reply('Method not allowed', 405)
  },
}
