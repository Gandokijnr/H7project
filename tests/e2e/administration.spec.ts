import { expect, test } from '@playwright/test'

test('opens an authorized client portfolio and previews an issued document', async ({
  page,
}) => {
  const staffId = 'fc000000-0000-4000-8000-000000000001'
  const customerId = 'fc000000-0000-4000-8000-000000000002'
  const documentId = 'fc000000-0000-4000-8000-000000000003'
  const member = {
    id: staffId,
    display_name: 'Administration test staff',
    department_id: null,
  }
  const permissions = ['admin.view']
  await page.addInitScript(
    ({ staffId }) => {
      sessionStorage.setItem(
        'sb-admin-test-auth-token',
        JSON.stringify({
          access_token: 'synthetic-admin-session',
          refresh_token: 'synthetic-admin-refresh',
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          token_type: 'bearer',
          user: { id: staffId },
        }),
      )
    },
    { staffId },
  )
  await page.route('**/api/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    let data: unknown
    switch (path) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://admin-test.example.test',
          key: 'sb_publishable_admin_test',
        }
        break
      case '/api/v1/auth/session':
        data = {
          profile: { ...member, active: true, manager_id: null },
          permissions,
          globalPermissions: permissions,
        }
        break
      case '/api/v1/core/directory':
        data = [member]
        break
      case '/api/v1/administration/customers':
        data = [{ id: customerId, full_name: 'Ada Buyer' }]
        break
      case '/api/v1/administration/portfolio':
        data = {
          customer: {
            id: customerId,
            full_name: 'Ada Buyer',
            email: 'ada@example.test',
          },
          lead: null,
          properties: [],
          offers: [],
        }
        break
      case '/api/v1/administration/history':
      case '/api/v1/administration/allocations':
        data = []
        break
      case '/api/v1/administration/documents':
        data = [
          {
            id: documentId,
            title: 'Offer letter',
            reference: 'MVP/2026/0001',
            status: 'issued',
            body: 'Approved verification fixture',
            author_id: staffId,
            created_at: '2026-12-03T10:00:00Z',
            issued_at: '2026-12-03T10:30:00Z',
            document_date: '2026-12-03',
          },
        ]
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({
      json: { data, requestId: 'administration-browser-test' },
    })
  })
  await page.goto('/workspace/administration')
  await page.getByRole('button', { name: 'Ada Buyer' }).click()
  await expect(page.getByRole('heading', { name: 'Ada Buyer' })).toBeVisible()
  await expect(
    page.getByRole('heading', { name: 'KYC documents' }),
  ).toHaveCount(0)
  await expect(
    page.getByRole('heading', { name: 'Purchases and payments' }),
  ).toHaveCount(0)
  await page
    .getByRole('button', { name: 'Offer letter · MVP/2026/0001' })
    .click()
  await expect(page.getByText('Approved verification fixture')).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Download final PDF' }),
  ).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Issue approved document' }),
  ).toHaveCount(0)
})
