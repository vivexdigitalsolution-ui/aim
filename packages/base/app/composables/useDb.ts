import type { SupabaseClient } from '@supabase/supabase-js'

export const useDb = () => {
  const profile = useState<any>('auth-profile', () => null)
  return withDemo(useNuxtApp().$supabase as SupabaseClient, () => profile.value)      // distributor and marketing: actions are practice only (utils/demoDb.ts)
}

/** One shared clock (updated every 30 s) so every countdown on screen ticks together. */
export const useNow = () => useState<number>('now', () => Date.now())
