import assert from 'node:assert/strict'

function stagingOrigin(name) {
  const value = process.env[name]
  if (!value) throw new Error('Set ' + name + ' for the staging smoke test.')
  const url = new URL(value)
  if (
    url.protocol !== 'https:' ||
    url.username ||
    url.password ||
    url.pathname !== '/' ||
    url.hash ||
    url.search
  )
    throw new Error(name + ' must be an HTTPS origin.')
  return url.origin
}
const app = stagingOrigin('HALL7_STAGING_URL')
const supabase = stagingOrigin('HALL7_STAGING_SUPABASE_URL')
async function get(path, status) {
  const response = await fetch(new URL(path, app), {
    signal: AbortSignal.timeout(10000),
    redirect: 'error',
  })
  assert.equal(response.status, status, 'Unexpected status from ' + path)
  return response.json()
}
assert.equal((await get('/api/v1/health/live', 200)).data.status, 'alive')
assert.equal((await get('/api/v1/health/ready', 200)).data.status, 'ready')
const auth = (await get('/api/v1/auth/config', 200)).data
assert.equal(new URL(auth.url).origin, supabase, 'Unexpected Supabase project')
const settings = await fetch(new URL('/auth/v1/settings', supabase), {
  headers: { apikey: auth.key },
  signal: AbortSignal.timeout(10000),
  redirect: 'error',
})
assert.equal(settings.status, 200, 'Supabase rejected the deployed browser key')
const authSettings = await settings.json()
assert.equal(authSettings.external?.email, true, 'Enable email authentication')
assert.equal(
  authSettings.mailer_autoconfirm,
  false,
  'Require email confirmation',
)
assert.equal(
  (await get('/api/v1/auth/bootstrap', 200)).data.enabled,
  true,
  'Configure server-side staff authentication',
)
await get('/api/v1/administration/customers', 401)
await get(
  '/api/v1/administration/documents/fc000000-0000-4000-8000-000000000001',
  401,
)
await get('/api/v1/finance/balances', 401)
console.log(
  'Staging readiness, Supabase Auth and project binding, and private endpoints verified.',
)
