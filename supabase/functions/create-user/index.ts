// create-user: staff add an AP holder (or an admin adds a staff member, a marketing person or a distributor) from AP holders > Add user.
// A distributor may also add marketing people to its own team (the role and team are fixed by the function, not by the request).
// 1. checks the caller is active staff (only an admin may create staff, Japan staff or admins), 2. sends Supabase's invitation email,
// 3. makes the new profile active with the chosen role and bid limit. A dealer starts on Free: plans are given in AIM > Membership.
// Deploy:  supabase functions deploy create-user   (project: Japan Auction).  The service key never leaves this function.
import { createClient } from 'npm:@supabase/supabase-js@2'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  try {
    const url = Deno.env.get('SUPABASE_URL')!
    const caller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') || '' } } })
    const staff = await caller.rpc('is_staff')
    // a distributor may add marketing people to its own team; nobody else outside staff may add anyone
    let distCaller: string | null = null
    if (staff.error || staff.data !== true) {
      const u = await caller.auth.getUser()
      const me = u.data.user ? await caller.from('profiles').select('id, role, status').eq('id', u.data.user.id).maybeSingle() : null
      if (me?.data?.role === 'distributor' && me.data.status === 'active') distCaller = me.data.id
      else return reply(403, { error: 'Staff only' })
    }
    // My team switched off for distributors (database update 157)
    if (distCaller && (await caller.rpc('aim_closed', { p_key: 'team' })).data === true) return reply(403, { error: 'My team is switched off for your account.' })

    const b = await req.json()
    const email = String(b.email || '').trim().toLowerCase()
    const role = distCaller ? 'marketing' : ['ap_holder', 'staff', 'admin', 'japan', 'manager', 'accounts', 'marketing', 'distributor'].includes(b.role) ? b.role : 'ap_holder'
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return reply(400, { error: 'Type a valid email address' })
    if (!b.redirect_to) return reply(400, { error: 'redirect_to is needed' })
    if (role !== 'ap_holder' && !distCaller) {
      const adm = await caller.rpc('is_admin')
      if (adm.error || adm.data !== true) return reply(403, { error: 'Only an admin can add staff or admins' })
    }

    const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } })
    const inv = await admin.auth.admin.inviteUserByEmail(email, {
      data: { company_name: b.company_name || null, contact_name: b.contact_name || null, phone: b.phone || null, whatsapp: b.whatsapp || null },
      redirectTo: b.redirect_to,
    })
    if (inv.error || !inv.data?.user) {
      const msg = inv.error?.message || 'The invitation could not be sent'
      return reply(400, { error: /already|registered|exists/i.test(msg) ? 'That email already has an account.' : msg })
    }
    const patch: Record<string, unknown> = { role, status: 'active' }
    if (role === 'marketing' || role === 'distributor') {
      if (b.company_name) patch.company_name = b.company_name
      if (b.contact_name) patch.contact_name = b.contact_name
      if (role === 'marketing') patch.distributor_id = distCaller || b.distributor_id || null
    }
    // dealers, marketing and distributors each follow a version (AIM black or Partner white); a marketing person a distributor adds gets the distributor's
    {
      let v = b.app_version
      if (distCaller) v = (await admin.from('profiles').select('app_version').eq('id', distCaller).maybeSingle()).data?.app_version
      if ((role === 'ap_holder' || role === 'marketing' || role === 'distributor') && (v === 'aim' || v === 'partner')) patch.app_version = v
    }
    if (role === 'ap_holder') {
      if (Number(b.bid_limit_jpy) > 0) patch.bid_limit_jpy = Number(b.bid_limit_jpy)
      if (b.fee_rule_id) patch.fee_rule_id = b.fee_rule_id
    }
    const up = await admin.from('profiles').update(patch).eq('id', inv.data.user.id)
    if (up.error) return reply(400, { error: 'The invitation was sent but the account could not be set up: ' + up.error.message })
    // a new account starts as a dealer, and the database then makes a dealer record for it; a marketing person, distributor or staff member is not a dealer, so that record goes
    if (role !== 'ap_holder') await admin.from('dealers').delete().eq('profile_id', inv.data.user.id)
    return reply(200, { ok: true, email, role })
  } catch (e) {
    return reply(500, { error: (e as Error).message })
  }
})
