import { expect, test } from '@playwright/test'

test('registers and closes a complaint through the Client Relations workspace', async ({
  page,
}) => {
  const member = {
    id: 'dd000000-0000-4000-8000-000000000001',
    display_name: 'Relations test officer',
    department_id: 'dd000000-0000-4000-8000-000000000002',
  }
  const customer = {
    id: 'dd000000-0000-4000-8000-000000000003',
    full_name: 'Acceptance customer',
    officer_id: member.id,
  }
  const category = {
    id: 'dd000000-0000-4000-8000-000000000004',
    name: 'Service complaint',
    active: true,
  }
  const ticketId = 'dd000000-0000-4000-8000-000000000005'
  const permissions = ['relations.view', 'relations.edit', 'relations.manage']
  let ticket: Record<string, unknown> | undefined
  await page.addInitScript(
    ({ id }) =>
      sessionStorage.setItem(
        'sb-relations-test-auth-token',
        JSON.stringify({
          access_token: 'synthetic-relations-session',
          refresh_token: 'synthetic-relations-refresh',
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          token_type: 'bearer',
          user: { id },
        }),
      ),
    member,
  )
  await page.route('**/api/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    let data: unknown = []
    switch (path) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://relations-test.example.test',
          key: 'sb_publishable_relations_test',
        }
        break
      case '/api/v1/auth/session':
        data = {
          profile: { ...member, active: true },
          permissions,
          globalPermissions: permissions,
        }
        break
      case '/api/v1/core/directory':
        data = [member]
        break
      case '/api/v1/core/departments':
        data = [{ id: member.department_id, name: 'Client Relations' }]
        break
      case '/api/v1/relations/customers':
        data = [customer]
        break
      case '/api/v1/relations/categories':
        data = [category]
        break
      case '/api/v1/relations/tickets':
        data = ticket ? [ticket] : []
        break
      case '/api/v1/relations/commands/ticket.create': {
        const payload = route.request().postDataJSON()
        expect(payload).toMatchObject({
          customerId: customer.id,
          categoryId: category.id,
          description: 'Customer callback requested',
          kind: 'complaint',
        })
        ticket = {
          id: ticketId,
          reference: 'CR-1',
          customer_id: customer.id,
          status: 'open',
          kind: 'complaint',
          revision: 0,
          priority: 'normal',
          department_id: member.department_id,
          assignee_id: null,
          description: payload.description,
          resolution_due_at: payload.resolutionDueAt,
        }
        data = { id: ticketId }
        break
      }
      case '/api/v1/relations/commands/ticket.assign':
        expect(route.request().postDataJSON()).toMatchObject({
          id: ticketId,
          revision: 0,
          staffId: member.id,
        })
        if (ticket)
          Object.assign(ticket, {
            status: 'assigned',
            revision: 1,
            assignee_id: member.id,
          })
        data = { id: ticketId }
        break
      case '/api/v1/relations/commands/ticket.status': {
        const payload = route.request().postDataJSON()
        expect(payload).toMatchObject({
          id: ticketId,
          revision: ticket?.revision,
        })
        if (ticket)
          Object.assign(ticket, {
            status: payload.status,
            revision: Number(ticket.revision) + 1,
            resolution: payload.notes,
          })
        data = { id: ticketId }
        break
      }
    }
    await route.fulfill({ json: { data, requestId: 'relations-browser-test' } })
  })
  await page.goto('/workspace/client-relations')
  await page
    .getByRole('combobox', { name: 'Customer', exact: true })
    .selectOption(customer.id)
  await page
    .getByRole('combobox', { name: 'Category', exact: true })
    .selectOption(category.id)
  await page
    .getByLabel('Resolution deadline', { exact: true })
    .fill('2036-12-05T10:00')
  await page
    .getByLabel('Description', { exact: true })
    .fill('Customer callback requested')
  await page.getByRole('button', { name: 'Register ticket' }).click()
  await expect(
    page.getByText('Ticket registered.', { exact: true }),
  ).toBeVisible()
  await page
    .getByRole('combobox', { name: 'Assign staff', exact: true })
    .selectOption(member.id)
  await page.getByRole('button', { name: 'Assign ticket' }).click()
  await page.getByRole('button', { name: 'Start work' }).click()
  await page.getByLabel('Resolution notes').fill('Callback completed.')
  await page.getByRole('button', { name: 'Resolve ticket' }).click()
  await page.getByRole('button', { name: 'Close ticket' }).click()
  await expect(
    page.getByRole('heading', { name: 'CR-1 · Closed' }),
  ).toBeVisible()
})
