import { expect, test } from '@playwright/test'

test('report and export endpoints require authentication', async ({
  request,
}) => {
  for (const format of ['', '&format=pdf', '&format=xlsx', '&format=csv']) {
    const response = await request.get(
      '/api/v1/reporting?from=2026-12-01&to=2026-12-03' + format,
    )
    expect(response.status()).toBe(401)
    expect(response.headers()['cache-control']).toContain('no-store')
  }
  expect((await request.get('/api/v1/reporting/me')).status()).toBe(401)
})

test('management reports apply filters and download the selected report', async ({
  page,
}) => {
  const id = '81000000-0000-4000-8000-000000000001'
  const taskId = '81000000-0000-4000-8000-000000000002'
  const profile = {
    id,
    display_name: 'Reporting tester',
    department_id: null,
    active: true,
    manager_id: null,
  }
  await page.addInitScript((staffId) => {
    sessionStorage.setItem(
      'sb-reporting-test-auth-token',
      JSON.stringify({
        access_token: 'synthetic-reporting-session',
        refresh_token: 'synthetic-refresh',
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        token_type: 'bearer',
        user: { id: staffId },
      }),
    )
  }, id)
  let lastApplied: URLSearchParams | undefined
  await page.route('**/api/v1/**', async (route) => {
    const url = new URL(route.request().url())
    let data: unknown
    if (url.pathname === '/api/v1/auth/config')
      data = {
        url: 'https://reporting-test.example.test',
        key: 'sb_publishable_browser_test',
      }
    else if (url.pathname === '/api/v1/auth/session')
      data = {
        profile,
        permissions: ['reporting.view', 'reporting.export'],
        globalPermissions: ['reporting.view', 'reporting.export'],
      }
    else if (url.pathname === '/api/v1/core/departments')
      data = [{ id, name: 'Finance' }]
    else if (url.pathname === '/api/v1/core/directory') data = [profile]
    else if (url.pathname === '/api/v1/core/tasks')
      data = [
        {
          id: taskId,
          title: 'Reconcile payments',
          assignee_id: id,
          priority: 'normal',
          due_on: '2026-12-04',
          status: 'open',
          created_at: '2026-12-03T15:00:00Z',
        },
      ]
    else if (url.pathname === '/api/v1/core/comments') data = []
    else if (url.pathname === '/api/v1/reporting/options')
      data = { projects: [], types: [] }
    else if (url.pathname === '/api/v1/reporting') {
      if (url.searchParams.get('format') === 'csv') {
        const { searchParams } = url
        searchParams.delete('format')
        expect(searchParams.toString()).toBe(lastApplied?.toString())
        data = {
          filename: 'hall7-finance-test.csv',
          mime: 'text/csv',
          content: Buffer.from('Collection,12345.67').toString('base64'),
        }
      } else {
        lastApplied = url.searchParams
        data = {
          from: '2026-12-01',
          to: '2026-12-03',
          previousFrom: '2026-11-28',
          previousTo: '2026-11-30',
          evaluatedAt: '2026-12-03T15:00:00Z',
          metrics: [
            {
              section: 'Finance',
              code: 'collections',
              label: 'Net verified collections',
              unit: 'NGN',
              current:
                url.searchParams.get('status') === 'rejected'
                  ? '0.00'
                  : '12345.67',
              previous: '100.00',
            },
          ],
          departments: [],
          work: [
            { id: taskId, title: 'Reconcile payments', dueOn: '2026-12-04' },
          ],
          kpis: [],
        }
      }
    } else {
      await route.fulfill({ status: 404 })
      return
    }
    await route.fulfill({ json: { data, requestId: 'reporting-test' } })
  })
  await page.goto('/workspace/reporting')
  await expect(
    page.getByRole('heading', { name: 'Management reporting' }),
  ).toBeVisible()
  await expect(page.getByText('₦12,345.67')).toBeVisible()
  await page.getByLabel('Payment transaction status').selectOption('rejected')
  await expect(page.getByRole('button', { name: 'CSV' })).toBeDisabled()
  await page.getByRole('button', { name: 'Apply filters' }).click()
  await expect(page.getByText('₦0.00', { exact: true })).toBeVisible()
  expect(lastApplied?.get('status')).toBe('rejected')
  const nextDownload = page.waitForEvent('download')
  await page.getByRole('button', { name: 'CSV' }).click()
  expect((await nextDownload).suggestedFilename()).toBe(
    'hall7-finance-test.csv',
  )
  await page.getByRole('link', { name: 'Reconcile payments' }).click()
  await expect(page).toHaveURL(new RegExp('/workspace/tasks\\?task=' + taskId))
  await expect(
    page.getByRole('heading', { name: 'Reconcile payments' }),
  ).toBeVisible()
})
