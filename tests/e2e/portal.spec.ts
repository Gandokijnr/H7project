import { expect, test } from '@playwright/test'

test('customer password form accepts invitation and recovery callback formats', async ({
  page,
}) => {
  for (const suffix of [
    '#type=invite&token_hash=test-invite',
    '?type=recovery&token_hash=test-recovery',
    '?code=test-pkce',
    '#type=recovery&access_token=test-access&refresh_token=test-refresh',
  ]) {
    await page.goto('/portal/login')
    await page.goto('/portal/password' + suffix)
    await expect(page.getByLabel('New password')).toBeVisible()
    await expect(page.getByLabel('Confirm password')).toBeVisible()
    await expect(page).toHaveURL(/\/portal\/password$/)
  }
  await page.goto('/portal/login')
  await page.goto('/portal/password#error_code=otp_expired')
  await expect(
    page.getByText('This link is invalid or expired.', { exact: false }),
  ).toBeVisible()
  await expect(page.getByLabel('New password')).toHaveCount(0)
})

test('private portal endpoints require a customer or authorized staff session', async ({
  request,
}) => {
  const id = 'bf120000-0000-4000-8000-000000000001'
  for (const path of [
    '/portal',
    '/portal/session',
    '/portal/document/invoice/' + id,
    '/portal/attachment/' + id,
    '/portal/staff',
  ]) {
    const response = await request.get('/api/v1' + path)
    expect(response.status()).toBe(401)
    expect(response.headers()['cache-control']).toContain('no-store')
  }
  expect(
    (
      await request.post('/api/v1/portal/commands', {
        data: { action: 'sign', id, consent: true },
      })
    ).status(),
  ).toBe(401)
})

test('customer portal fits a mobile viewport and submits evidence and a support ticket', async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 })
  const id = 'bf120000-0000-4000-8000-000000000010'
  const category = 'bf120000-0000-4000-8000-000000000011'
  let created = false
  let uploaded = false
  await page.addInitScript((user) => {
    sessionStorage.setItem(
      'sb-hall7-customer-auth-token',
      JSON.stringify({
        access_token: 'synthetic-portal-session',
        refresh_token: 'synthetic-portal-refresh',
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        token_type: 'bearer',
        user: { id: user },
      }),
    )
  }, id)
  await page.route('**/api/v1/**', async (route) => {
    const url = new URL(route.request().url())
    let data: unknown
    switch (url.pathname) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://portal-test.example.test',
          key: 'sb_publishable_browser_test',
        }
        break
      case '/api/v1/portal':
        data = {
          name: 'Customer One',
          purchases: [
            {
              id,
              project: 'Test Development',
              unit: 'Unit 17',
              type: 'Apartment',
              area: 120,
              contracted: '1000.00',
              verified: '400.00',
              outstanding: '600.00',
              allocation: 'allocated',
              installments: [
                {
                  due: '2026-12-10',
                  label: 'Installment 1',
                  expected: '600.00',
                  outstanding: '600.00',
                },
              ],
              payments: [
                {
                  date: '2026-12-01',
                  kind: 'payment',
                  amount: '400.00',
                  reference: 'TEST-PAY',
                },
              ],
            },
          ],
          documents: [],
          updates: [],
          messages: [],
          questionnaires: [],
          categories: [{ id: category, name: 'Property enquiry' }],
          uploads: uploaded
            ? [
                {
                  id,
                  purchase: id,
                  ticket: null,
                  submitted: '2026-12-03T10:00:00Z',
                  reviewed: null,
                },
              ]
            : [],
          tickets: created
            ? [
                {
                  id,
                  reference: 'CR-1001',
                  status: 'open',
                  kind: 'complaint',
                  description: 'Please check my handover date',
                },
              ]
            : [],
        }
        break
      case '/api/v1/portal/uploads':
        expect(url.searchParams.get('id')).toBe(id)
        expect(route.request().headers()['content-type']).toBe(
          'application/pdf',
        )
        expect(
          route.request().postDataBuffer()?.subarray(0, 5).toString(),
        ).toBe('%PDF-')
        uploaded = true
        data = { id }
        break
      case '/api/v1/portal/commands':
        expect(route.request().postDataJSON()).toMatchObject({
          action: 'ticket',
          category,
          kind: 'complaint',
        })
        created = true
        data = { id }
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({ json: { data, requestId: 'portal-test' } })
  })
  await page.goto('/portal')
  await expect(
    page.getByRole('heading', { name: 'Test Development · Unit 17' }),
  ).toBeVisible()
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(390)
  await expect(page.getByText('₦600.00', { exact: true })).toBeVisible()
  await page.getByLabel('Submit payment evidence').setInputFiles({
    name: 'evidence.pdf',
    mimeType: 'application/pdf',
    buffer: Buffer.from('%PDF-1.4 test'),
  })
  await expect(page.getByText('Awaiting review')).toBeVisible()
  await expect(page.getByText('₦600.00', { exact: true })).toBeVisible()
  await page.getByRole('button', { name: 'Support', exact: true }).click()
  await page.getByRole('combobox', { name: 'Type' }).selectOption('complaint')
  await page.getByLabel('Category').selectOption(category)
  await page.getByLabel('Details').fill('Please check my handover date')
  await page.getByRole('button', { name: 'Submit ticket' }).click()
  await expect(
    page.getByRole('heading', { name: 'CR-1001 · Open' }),
  ).toBeVisible()
})
