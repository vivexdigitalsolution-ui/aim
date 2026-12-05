// Single-page app (no server): `nuxt generate` writes static files to .output/public, which the website host and the
// Capacitor Android app both serve. The logic comes from the shared @aim/core package (also used by the lite app and the scraper).
import { fileURLToPath } from 'node:url'

export default defineNuxtConfig({
  extends: ['../../packages/base'],    // Supabase client, useAuth, useDb / useNow
  compatibilityDate: '2026-01-01',
  ssr: false,
  devtools: { enabled: false },
  // full paths, not '~/…': the hub builds on top of this app, and there '~' means the hub's own folder
  css: ['main', 'auth', 'members', 'partner'].map((f) => fileURLToPath(new URL(`./app/assets/${f}.css`, import.meta.url))),
  build: { transpile: ['@aim/core'] },
  app: {
    pageTransition: { name: 'page', mode: 'out-in' },
    head: {
      title: 'AIM - Auction Import Margin',
      meta: [
        { name: 'viewport', content: 'width=device-width, initial-scale=1, viewport-fit=cover' },
        { name: 'theme-color', content: '#0f0f11' },
      ],
    },
  },
})
