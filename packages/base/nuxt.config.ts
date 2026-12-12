// Shared by apps/aim (full) and apps/lite: single-page app, the Supabase connection, sign-in state (useAuth) and one clock (useNow).
// Each app has its own .env with NUXT_PUBLIC_SUPABASE_URL / NUXT_PUBLIC_SUPABASE_KEY.
import { fileURLToPath } from 'node:url'

export default defineNuxtConfig({
  ssr: false,
  css: ['money', 'busy', 'standard'].map((f) => fileURLToPath(new URL(`./app/assets/${f}.css`, import.meta.url))),
  runtimeConfig: {
    public: {
      appKind: 'full',
      hub: false,          // true in apps/hub, the staff app
      outsiderUrl: '',     // set in apps/hub: where links for dealers and buyers point (empty = this site)
      partnerUrl: '',      // set in apps/hub: the address Partner dealers are sent to (empty = as outsiderUrl)
      supabaseUrl: process.env.NUXT_PUBLIC_SUPABASE_URL || '',
      supabaseKey: process.env.NUXT_PUBLIC_SUPABASE_KEY || '',
      // Google FCM (phone and browser notifications): Firebase console > Project settings > Your apps (Web). Empty = notifications show as "not set up yet".
      firebase: {
        apiKey: process.env.NUXT_PUBLIC_FIREBASE_API_KEY || '', authDomain: process.env.NUXT_PUBLIC_FIREBASE_AUTH_DOMAIN || '', projectId: process.env.NUXT_PUBLIC_FIREBASE_PROJECT_ID || '',
        messagingSenderId: process.env.NUXT_PUBLIC_FIREBASE_SENDER_ID || '', appId: process.env.NUXT_PUBLIC_FIREBASE_APP_ID || '', vapidKey: process.env.NUXT_PUBLIC_FIREBASE_VAPID_KEY || '',
      },
    },
  },
})
