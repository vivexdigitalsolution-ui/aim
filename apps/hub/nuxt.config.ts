// The HUB (hub.paw-j.com): the staff app. No second copy of any screen: it is built on top of the AIM app (and through it the shared base layer),
// and only brings its own menu, its own staff-only gate and its own sign-in page. Screens that are for outsiders are left out of the build's routes.
import { fileURLToPath } from 'node:url'
const OUTSIDERS = ['/register', '/for-you', '/buylist', '/preferences', '/today', '/upgrade', '/my-plan', '/checkout', '/payments', '/orders', '/watchlist', '/t/', '/r/', '/confirm-intro/', '/terms', '/privacy', '/verify', '/search', '/about']

export default defineNuxtConfig({
  extends: ['../aim'],
  compatibilityDate: '2026-01-01',
  ssr: false,
  devtools: { enabled: false },
  build: { transpile: ['@aim/core'] },
  runtimeConfig: {
    public: {
      hub: true,
      // where dealers, buyers and introducers go: links made in the hub for them point here, never at the hub
      outsiderUrl: process.env.NUXT_PUBLIC_OUTSIDER_URL || 'https://aim.paw-j.com',
      // the private file store (invoices and receipts of costs), a Cloudflare Worker with an R2 bucket
      filesUrl: process.env.NUXT_PUBLIC_FILES_URL || 'https://files.paw-j.com',
      partnerUrl: process.env.NUXT_PUBLIC_PARTNER_URL || 'https://partner.paw-j.com',
    },
  },
  app: {
    head: {
      title: 'PAW-J Hub',
      meta: [
        { name: 'viewport', content: 'width=device-width, initial-scale=1, viewport-fit=cover' },
        { name: 'theme-color', content: '#0f0f11' },
        { name: 'robots', content: 'noindex, nofollow' },
      ],
    },
  },
  hooks: {
    'pages:extend'(pages) {
      // the bidding and One price cars: the AIM cars screen, under its own name in the hub
      pages.push({ name: 'bid-one-price', path: '/bid-one-price', file: fileURLToPath(new URL('../aim/app/pages/cars/index.vue', import.meta.url)) })
      // Sales orders: the shared orders and money screen, under its own name in the hub
      pages.push({ name: 'sales-orders', path: '/sales-orders', file: fileURLToPath(new URL('../../packages/base/app/pages/money/index.vue', import.meta.url)) })
      const out = (p: string) => OUTSIDERS.some((o) => (o.endsWith('/') ? p.startsWith(o) : p === o || p.startsWith(o + '/')))
      for (let i = pages.length - 1; i >= 0; i--) if (out(pages[i]!.path)) pages.splice(i, 1)
    },
  },
})
