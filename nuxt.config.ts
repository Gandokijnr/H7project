import tailwindcss from '@tailwindcss/vite'

export default defineNuxtConfig({
  compatibilityDate: '2025-07-15',
  devtools: { enabled: false },
  modules: ['@pinia/nuxt', '@nuxt/eslint'],
  css: ['~/assets/css/main.css'],
  vite: { plugins: [tailwindcss()] },
  $development: { runtimeConfig: { appEnvironment: 'development' } },
  runtimeConfig: {
    appEnvironment: '',
    supabaseUrl: '',
    supabasePublishableKey: '',
    supabaseSecretKey: '',
    appOrigin: '',
  },
  nitro: {
    preset: process.env.VERCEL ? 'vercel' : 'node-server',
    externals: {
      inline: [
        'pdf-lib',
        '@pdf-lib/fontkit',
        '@pdf-lib/standard-fonts',
        '@pdf-lib/upng',
        'pako',
        'tslib',
      ],
    },
    serverAssets: [
      {
        baseName: 'finance-fonts',
        dir: 'node_modules/@fontsource/noto-sans/files',
        pattern: '**/noto-sans-{latin,latin-ext}-400-normal.woff',
      },
    ],
  },
  app: {
    head: {
      title: 'Hall 7 ERP',
      htmlAttrs: { lang: 'en' },
      meta: [{ name: 'robots', content: 'noindex, nofollow' }],
    },
  },
  routeRules: {
    '/**': {
      headers: {
        'x-content-type-options': 'nosniff',
        'x-frame-options': 'DENY',
        'referrer-policy': 'no-referrer',
      },
    },
    '/api/**': { headers: { 'cache-control': 'no-store' } },
    '/auth/**': { headers: { 'cache-control': 'no-store' } },
    '/workspace/**': { headers: { 'cache-control': 'no-store' } },
    '/portal': { headers: { 'cache-control': 'private, no-store' } },
    '/portal/**': { headers: { 'cache-control': 'private, no-store' } },
  },
})
