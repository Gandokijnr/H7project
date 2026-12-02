import { expect, test } from '@playwright/test'

test('opens a purchase with official balances and previews its invoice', async ({
  page,
}) => {
  const member = {
    id: 'fb000000-0000-4000-8000-000000000001',
    display_name: 'Finance test staff',
    department_id: null,
  }
  const purchaseId = 'fb000000-0000-4000-8000-000000000002'
  const invoiceId = 'fb000000-0000-4000-8000-000000000003'
  const permissions = ['finance.view']
  const snapshot = {
    customer: 'Ada Buyer',
    project: 'The Cape',
    unit: 'CAPE-12',
  }
  await page.addInitScript(({ id }) => {
    sessionStorage.setItem(
      'sb-finance-test-auth-token',
      JSON.stringify({
        access_token: 'synthetic-finance-session',
        refresh_token: 'synthetic-finance-refresh',
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        token_type: 'bearer',
        user: { id },
      }),
    )
  }, member)
  await page.route('**/api/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    let data: unknown
    switch (path) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://finance-test.example.test',
          key: 'sb_publishable_finance_test',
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
      case '/api/v1/finance/purchases':
        data = [
          {
            id: purchaseId,
            project_id: 'project',
            snapshot,
            agreed_price: '10000.00',
            discount: '0',
            status: 'active',
            purchased_on: '2026-12-01',
            payment_terms: 'Deposit and final installment',
          },
        ]
        break
      case '/api/v1/finance/balances':
        data = [
          {
            id: purchaseId,
            snapshot,
            agreed_price: '10000.00',
            approved_discount: '0',
            contracted: '10000.00',
            verified: '2000.00',
            gross: '2000.00',
            refunded: '0',
            reversed: '0',
            outstanding: '8000.00',
            overdue: '0',
            credit: '0',
            completion: '20.00',
          },
        ]
        break
      case '/api/v1/finance/invoices':
        data = [
          {
            id: invoiceId,
            number: 'INV-42',
            amount: '3000.00',
            status: 'issued',
            collection_status: 'partially_paid',
            issued_on: '2026-12-02',
            due_on: '2026-12-21',
            snapshot,
            lines: [{ description: 'Initial deposit', amount: '3000.00' }],
          },
        ]
        break
      case '/api/v1/finance/installments':
      case '/api/v1/finance/installment-balances':
      case '/api/v1/finance/payments':
      case '/api/v1/finance/methods':
      case '/api/v1/finance/history':
        data = []
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({ json: { data, requestId: 'finance-browser-test' } })
  })
  await page.goto('/workspace/finance')
  await page.getByRole('button', { name: 'Ada Buyer · CAPE-12' }).click()
  await expect(page.getByText('₦8,000.00', { exact: true })).toBeVisible()
  await expect(page.getByText('20.00%', { exact: true })).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Record payment' }),
  ).toHaveCount(0)
  await page.getByRole('button', { name: 'Preview invoice' }).click()
  await expect(
    page.getByRole('heading', { name: 'Invoice INV-42' }),
  ).toBeVisible()
  await expect(page.getByText('Initial deposit', { exact: true })).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Download invoice PDF' }),
  ).toBeVisible()
})
