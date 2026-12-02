import { expect, test } from '@playwright/test'

test('registers a lead, records a call, and displays the contacted lead in Kanban', async ({
  page,
}) => {
  const member = {
    id: 'f6000000-0000-4000-8000-000000000001',
    display_name: 'CRM test staff',
    department_id: null,
  }
  const leadId = 'f6000000-0000-4000-8000-000000000002'
  const permissions = ['sales.view', 'sales.create', 'sales.edit']
  const timestamp = '2026-12-03T10:00:00Z'
  let lead: Record<string, unknown> | undefined
  let activity: Record<string, unknown> | undefined
  await page.addInitScript(({ id }) => {
    sessionStorage.setItem(
      'sb-crm-test-auth-token',
      JSON.stringify({
        access_token: 'synthetic-crm-session',
        refresh_token: 'synthetic-crm-refresh',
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
          url: 'https://crm-test.example.test',
          key: 'sb_publishable_crm_test',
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
      case '/api/v1/sales/leads':
        data = lead ? [lead] : []
        break
      case '/api/v1/sales/activities':
        data = activity ? [activity] : []
        break
      case '/api/v1/sales/criteria':
      case '/api/v1/sales/inspections':
      case '/api/v1/sales/customers':
      case '/api/v1/sales/offers':
        data = []
        break
      case '/api/v1/sales/commands/lead.create':
        expect(route.request().postDataJSON()).toMatchObject({
          fullName: 'Ada Prospect',
          email: 'ada@example.com',
          source: 'website',
        })
        lead = {
          id: leadId,
          full_name: 'Ada Prospect',
          email: 'ada@example.com',
          source: 'website',
          stage: 'lead_generated',
          criterion_ids: [],
          score: 0,
          created_at: timestamp,
          stage_at: timestamp,
        }
        data = { id: leadId }
        break
      case '/api/v1/sales/commands/lead.activity':
        expect(route.request().postDataJSON()).toEqual({
          id: leadId,
          kind: 'call',
          body: 'Discussed property preferences.',
        })
        if (lead) lead.last_contacted_at = timestamp
        activity = {
          id: '1',
          actor_id: member.id,
          kind: 'call',
          body: 'Discussed property preferences.',
          original_lead_id: leadId,
          created_at: timestamp,
        }
        data = { id: leadId }
        break
      case '/api/v1/sales/commands/lead.stage':
        expect(route.request().postDataJSON()).toEqual({
          id: leadId,
          stage: 'contacted',
        })
        if (lead) lead.stage = 'contacted'
        data = { id: leadId }
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({ json: { data, requestId: 'crm-browser-test' } })
  })
  await page.goto('/workspace/sales')
  await page.getByRole('button', { name: 'Register lead' }).click()
  await page.getByLabel('Full name').fill('Ada Prospect')
  await page.getByLabel('Email', { exact: true }).fill('ada@example.com')
  await page.getByRole('button', { name: 'Save lead' }).click()
  await expect(
    page.getByRole('heading', { name: 'Ada Prospect' }),
  ).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Mark contacted' }),
  ).toHaveCount(0)
  await page.getByLabel('Activity note').fill('Discussed property preferences.')
  await page.getByRole('button', { name: 'Record activity' }).click()
  await expect(
    page.getByText('Discussed property preferences.', { exact: true }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Mark contacted' }).click()
  await expect(
    page.getByText('Contacted', { exact: true }).first(),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Close lead' }).click()
  await page.getByRole('button', { name: 'Kanban' }).click()
  const lane = page
    .getByRole('heading', { name: 'Contacted', exact: true })
    .locator('..')
  await expect(lane.getByRole('button', { name: /Ada Prospect/ })).toBeVisible()
})
