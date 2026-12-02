import { defineConfig, devices } from '@playwright/test'

const port = process.env.HALL7_E2E_PORT ?? '3010'
const baseURL = `http://127.0.0.1:${port}`
const withSupabase = process.env.HALL7_E2E_SUPABASE === '1'
const channel = process.env.HALL7_E2E_BROWSER_CHANNEL

export default defineConfig({
  testDir: './tests/e2e',
  forbidOnly: !!process.env.CI,
  use: { baseURL },
  projects: [
    { name: 'chromium', use: { ...devices['Desktop Chrome'], channel } },
  ],
  webServer: {
    command: 'node .output/server/index.mjs',
    url: `${baseURL}/api/v1/health/live`,
    env: {
      NITRO_HOST: '127.0.0.1',
      NITRO_PORT: port,
      NUXT_APP_ENVIRONMENT: 'development',
      NUXT_SUPABASE_URL: withSupabase
        ? (process.env.NUXT_SUPABASE_URL ?? '')
        : '',
      NUXT_SUPABASE_PUBLISHABLE_KEY: withSupabase
        ? (process.env.NUXT_SUPABASE_PUBLISHABLE_KEY ?? '')
        : '',
      NUXT_SUPABASE_SECRET_KEY: withSupabase
        ? (process.env.NUXT_SUPABASE_SECRET_KEY ?? '')
        : '',
      NUXT_APP_ORIGIN: withSupabase ? (process.env.NUXT_APP_ORIGIN ?? '') : '',
    },
  },
})
