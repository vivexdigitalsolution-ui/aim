import { createClient } from '@supabase/supabase-js'

export default defineNuxtPlugin(() => {
  // An invitation or password link must open the password page. Supabase sends it to the site's front page when the address it
  // was asked to use is not on its allowed list, and there the sign-in would be lost: pass it on to /reset.
  const hash = new URLSearchParams(location.hash.replace(/^#/, ''))
  const emailLink = (!!hash.get('access_token') && ['invite', 'recovery'].includes(hash.get('type') || '')) || !!hash.get('error_code')
  if (emailLink && location.pathname !== '/reset') location.replace('/reset' + location.hash)
  const { supabaseUrl, supabaseKey } = useRuntimeConfig().public
  if (!supabaseUrl || !supabaseKey) throw new Error('Supabase is not configured: set NUXT_PUBLIC_SUPABASE_URL and NUXT_PUBLIC_SUPABASE_KEY in .env')
  const supabase = createClient(supabaseUrl, supabaseKey, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false } })
  return { provide: { supabase } }
})
