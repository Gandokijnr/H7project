import { expect, test } from '@playwright/test'

const withSupabase = process.env.HALL7_E2E_SUPABASE === '1'

test('renders the foundation and reflects database readiness', async ({
  page,
}) => {
  await page.goto('/')
  await expect(
    page.getByRole('heading', { name: 'System status' }),
  ).toBeVisible()
  await expect(
    page.getByText(withSupabase ? 'Connected' : 'Unavailable', { exact: true }),
  ).toBeVisible()
})

test('renders the first-administrator registration page', async ({ page }) => {
  await page.goto('/hall7_ipass')
  await expect(
    page.getByRole('heading', { name: 'Register the first administrator' }),
  ).toBeVisible()
  await expect(
    page.getByText(
      'First-administrator registration is not configured for this deployment.',
    ),
  ).toBeVisible()
})

test('links staff sign-in to first-administrator registration', async ({
  page,
}) => {
  await page.goto('/auth/login')
  await expect(
    page.getByRole('link', { name: 'Register the first administrator' }),
  ).toHaveAttribute('href', '/hall7_ipass')
})

test('serves liveness with a correlation ID and no cache', async ({
  request,
}) => {
  const response = await request.get('/api/v1/health/live')
  expect(response.status()).toBe(200)
  expect(response.headers()['cache-control']).toBe('no-store')
  const body = await response.json()
  expect(body.requestId).toMatch(/^[0-9a-f-]{36}$/)
  expect(response.headers()['x-request-id']).toBe(body.requestId)
  expect(body.data).toEqual({ status: 'alive' })
})

test('reports readiness through the migrated PostgreSQL function', async ({
  request,
}) => {
  const response = await request.get('/api/v1/health/ready')
  const body = await response.json()
  expect(response.status()).toBe(withSupabase ? 200 : 503)
  if (withSupabase) expect(body.data).toEqual({ status: 'ready' })
  else
    expect(body.error).toEqual({
      code: 'UNAVAILABLE',
      message: 'A required service is unavailable.',
    })
  expect(body.requestId).toBe(response.headers()['x-request-id'])
})

test('rejects an unauthenticated session request', async ({ request }) => {
  const response = await request.get('/api/v1/auth/session')
  expect(response.status()).toBe(401)
  expect((await response.json()).error.code).toBe('UNAUTHENTICATED')
  const commands = [
    '/api/v1/auth/invitations',
    '/api/v1/core/commands/workflow.approve',
    '/api/v1/inventory/commands/unit.save',
    '/api/v1/finance/commands/payment.settle',
  ]
  for (const path of commands) {
    const denied = await request.post(path, { data: {} })
    expect(denied.status()).toBe(401)
    expect((await denied.json()).error.code).toBe('UNAUTHENTICATED')
  }
})

test('redirects an unauthenticated workspace visitor to staff sign-in', async ({
  page,
}) => {
  await page.goto('/workspace/staff')
  await expect(page).toHaveURL(/\/auth\/login$/)
  await expect(
    page.getByRole('heading', { name: 'Staff sign in' }),
  ).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Sign in', exact: true }),
  ).toBeVisible()
})
