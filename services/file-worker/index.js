// The file store: every uploaded file and picture, kept in Cloudflare R2.
// Only the ready stock pictures are public to view. Every other request carries the person's own Supabase sign-in; the database decides whether that person may use that path.
//   /f/costs/<cost id>/<file name>                  staff only            (cost_file_auth)
//   /f/payables/<uuid>/<file name>                 staff only            (pay_file_auth)
//   /f/cars/<JP-0001>/<folder>/<file name>          staff read and write; the dealer of the car reads what staff let them see   (car_file_auth)
//   /f/order-files/<folders>/<file name>            sales slips, papers, bank statements   (file_auth, 10 MB, never overwritten)
//   /f/introducer-ids/<user id>/<file name>         the person and admins                  (file_auth, 10 MB, never overwritten)
//   /f/stock-cars/<car id>/<file name>              anyone views; admin and manager add or remove (file_auth, 10 MB)
//   PUT upload (25 MB at most; PDF or an image)   GET read   DELETE remove
const MAX = 25 * 1024 * 1024
const SMALL = 10 * 1024 * 1024      // the limit the old Supabase folders had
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
    // moved here from Supabase Storage: the old bucket's name is the first folder
    const moved = /^(order-files|introducer-ids|stock-cars)\/([A-Za-z0-9_-]{1,60}\/){1,3}[A-Za-z0-9._-]{1,140}$/.exec(key)?.[1]
    if (!isCost && !isCar && !isPay && !moved) return reply('Bad path', 400)
    const max = moved ? SMALL : MAX

    if (moved === 'stock-cars' && request.method === 'GET') {
      const obj = await env.FILES.get(key)
      if (!obj) return reply('Not found', 404)
      return reply(obj.body, 200, { 'content-type': obj.httpMetadata?.contentType || 'application/octet-stream', 'cache-control': 'public, max-age=86400', 'content-disposition': 'inline' })
    }

    const auth = request.headers.get('authorization') || ''
    if (!/^Bearer [\w.-]+$/.test(auth)) return reply('Sign in first', 401)
    const write = request.method === 'PUT' || request.method === 'DELETE'
    const ask = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${moved ? 'file_auth' : isCost ? 'cost_file_auth' : isPay ? 'pay_file_auth' : 'car_file_auth'}`, {
      method: 'POST', headers: { apikey: env.SUPABASE_KEY, authorization: auth, 'content-type': 'application/json' },
      body: JSON.stringify(moved ? { p_path: key, p_action: request.method === 'PUT' ? 'put' : request.method === 'DELETE' ? 'delete' : 'read' } : isCost || isPay ? { p_path: key } : { p_path: key, p_write: write }),
    })
    if (!ask.ok || (await ask.json()) !== true) return reply('Not allowed', 403)

    if (request.method === 'PUT') {
      const type = (request.headers.get('content-type') || '').split(';')[0].trim().toLowerCase()
      if (!TYPES.has(type)) return reply('Only a PDF or a picture', 415)
      const len = Number(request.headers.get('content-length') || 0)
      if (!len || len > max) return reply(`The file is empty or over ${max / 1048576} MB`, 413)
      const body = await request.arrayBuffer()
      if (body.byteLength > max) return reply(`The file is over ${max / 1048576} MB`, 413)
      // a sent slip or ID copy stays as it was sent
      if ((moved === 'order-files' || moved === 'introducer-ids') && await env.FILES.head(key)) return reply('A file with this name is already there', 409)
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
