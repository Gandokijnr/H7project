import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import {
  expect,
  test,
  type APIRequestContext,
  type Page,
} from '@playwright/test'
import { createClient } from '@supabase/supabase-js'

const enabled = process.env.HALL7_E2E_STAFF === '1'
test.skip(!enabled, 'Requires a disposable local Supabase stack and Mailpit.')

function localUrl(name: string) {
  const url = new URL(process.env[name] ?? '')
  if (!['localhost', '127.0.0.1', '[::1]'].includes(url.hostname))
    throw new Error(`${name} must use loopback for staff acceptance tests.`)
  return url.href
}

async function signIn(page: Page, email: string, password: string) {
  await page.goto('/auth/login')
  await page.getByLabel('Work email').fill(email)
  await page.getByLabel('Password', { exact: true }).fill(password)
  await page.getByRole('button', { name: 'Sign in', exact: true }).click()
  await expect(
    page.getByRole('heading', { name: 'Assigned tasks' }),
  ).toBeVisible()
}

async function followEmail(
  page: Page,
  email: string,
  subject: string,
  password: string,
) {
  const mailpit = localUrl('HALL7_E2E_MAIL_URL')
  let link: string | undefined
  await expect
    .poll(
      async () => {
        const response = await fetch(new URL('/api/v1/messages', mailpit))
        const inbox = (await response.json()) as {
          messages: { ID: string; Subject: string; To: { Address: string }[] }[]
        }
        const item = inbox.messages.find(
          (message) =>
            message.Subject === subject &&
            message.To.some((recipient) => recipient.Address === email),
        )
        if (!item) return false
        const message = await fetch(
          new URL('/api/v1/message/' + item.ID, mailpit),
        )
        const { HTML } = (await message.json()) as { HTML: string }
        link = /href="([^"]+\/auth\/password#[^"]+)"/
          .exec(HTML)?.[1]
          ?.replaceAll('&amp;', '&')
        return !!link
      },
      { timeout: 20000 },
    )
    .toBe(true)
  if (!link) throw new Error('Expected a password link in the local mailbox.')
  const url = new URL(link)
  await page.goto(url.pathname + url.hash)
  await page.getByLabel('New password').fill(password)
  await page.getByLabel('Confirm password').fill(password)
  await page.getByRole('button', { name: 'Save password' }).click()
  await expect(
    page.getByRole('heading', { name: 'Assigned tasks' }),
  ).toBeVisible()
  expect(new URL(page.url()).hash).toBe('')
}

function api(request: APIRequestContext, token: string) {
  const headers = { authorization: `Bearer ${token}` }
  return {
    get: (path: string) => request.get(path, { headers }),
    post: (path: string, data: object) => request.post(path, { headers, data }),
    async command(action: string, data: object) {
      const response = await request.post('/api/v1/core/commands/' + action, {
        headers,
        data,
      })
      expect(response.status()).toBe(200)
      const body = (await response.json()) as { data: { id: string } }
      return body.data.id
    },
  }
}

test('invites staff and enforces permissions, workflow order and deactivation', async ({
  browser,
  page,
  request,
  baseURL,
}) => {
  test.setTimeout(120000)
  const url = localUrl('NUXT_SUPABASE_URL')
  const postgres = localUrl('HALL7_E2E_DB_URL')
  const secret = process.env.NUXT_SUPABASE_SECRET_KEY ?? ''
  const key = process.env.NUXT_SUPABASE_PUBLISHABLE_KEY ?? ''
  const suffix = randomUUID().slice(0, 8)
  const adminEmail = 'hall7-test-admin@example.test'
  const inviteEmail = `staff-${suffix}@example.test`
  const password = `H7-${randomUUID()}!a`
  const resetPassword = `H7-${randomUUID()}!b`
  const options = { auth: { persistSession: false, autoRefreshToken: false } }
  const service = createClient(url, secret, options)
  const { data: directory, error: listingError } =
    await service.auth.admin.listUsers()
  expect(listingError?.status).toBeUndefined()
  const existing = directory.users.find((user) => user.email === adminEmail)
  const bootstrap = existing
    ? await service.auth.admin.updateUserById(existing.id, { password })
    : await service.auth.admin.createUser({
        email: adminEmail,
        password,
        email_confirm: true,
      })
  expect(bootstrap.error?.status).toBeUndefined()
  execFileSync(
    'psql',
    [
      '-v',
      `staff_email=${adminEmail}`,
      '-v',
      'staff_name=Verification administrator',
      '-f',
      'supabase/bootstrap-administrator.sql',
    ],
    { env: { ...process.env, PGDATABASE: postgres }, stdio: 'pipe' },
  )

  await signIn(page, adminEmail, password)
  await page.getByRole('button', { name: 'People and organization' }).click()
  await page.getByRole('link', { name: 'Staff accounts', exact: true }).click()
  await page.getByLabel('Full name').fill(`Invited staff ${suffix}`)
  await page.getByLabel('Work email').fill(inviteEmail)
  await page
    .getByLabel('Department', { exact: true })
    .selectOption({ label: 'Finance' })
  await page.getByRole('button', { name: 'Send invitation' }).click()
  await expect(page.getByText('Invitation sent.')).toBeVisible()

  const invitedContext = await browser.newContext({ baseURL })
  try {
    const invitedPage = await invitedContext.newPage()
    await followEmail(
      invitedPage,
      inviteEmail,
      'Your Hall 7 ERP invitation',
      password,
    )
    await expect(
      invitedPage.getByRole('link', { name: 'Staff accounts', exact: true }),
    ).toHaveCount(0)
    await invitedPage
      .getByText(`Invited staff ${suffix}`, { exact: true })
      .click()
    await invitedPage.getByRole('button', { name: 'Sign out' }).click()
    await expect(
      invitedPage.getByRole('heading', { name: 'Staff sign in' }),
    ).toBeVisible()
    await invitedPage.getByRole('button', { name: 'Forgot password?' }).click()
    await invitedPage.getByLabel('Work email').fill(inviteEmail)
    await invitedPage.getByRole('button', { name: 'Send reset email' }).click()
    await followEmail(
      invitedPage,
      inviteEmail,
      'Reset your Hall 7 ERP password',
      resetPassword,
    )
  } finally {
    await invitedContext.close()
  }

  const adminClient = createClient(url, key, options)
  const adminLogin = await adminClient.auth.signInWithPassword({
    email: adminEmail,
    password,
  })
  const inviteLogin = await createClient(
    url,
    key,
    options,
  ).auth.signInWithPassword({ email: inviteEmail, password: resetPassword })
  if (
    !adminLogin.data.session ||
    !inviteLogin.data.session ||
    !inviteLogin.data.user
  )
    throw new Error('Expected staff sessions.')
  const staffId = inviteLogin.data.user.id
  const administrator = api(request, adminLogin.data.session.access_token)
  const staff = api(request, inviteLogin.data.session.access_token)
  const sessionResponse = await staff.get('/api/v1/auth/session')
  expect(sessionResponse.status()).toBe(200)
  const { data: session } = await sessionResponse.json()
  expect(session.profile.department_id).toBeTruthy()
  const staffName = session.profile.display_name as string
  const staffDepartment = session.profile.department_id as string
  expect(
    (
      await staff.post('/api/v1/core/commands/department.save', {
        name: 'Unauthorized department',
      })
    ).status(),
  ).toBe(403)

  const department = await administrator.command('department.save', {
    name: 'Verification department ' + suffix,
  })
  await administrator.command('staff.edit', {
    id: staffId,
    displayName: staffName,
    departmentId: department,
    active: true,
  })
  await administrator.command('department.save', {
    id: department,
    name: 'Verification department ' + suffix,
    headId: staffId,
  })
  const role = await administrator.command('role.save', {
    name: 'Verification approver ' + suffix,
    permissions: ['workflows.approve', 'workflows.reject', 'tasks.edit'],
  })
  await administrator.command('role.assign', {
    staffId,
    roleId: role,
    scope: 'assigned',
  })
  const version = await administrator.command('workflow.publish', {
    name: 'Verification approval ' + suffix,
    steps: [{ name: 'Review', approverId: staffId }],
  })
  const workflow = await administrator.command('workflow.create', {
    title: 'Workflow ' + suffix,
    versionId: version,
  })
  expect(
    (
      await administrator.post('/api/v1/core/commands/workflow.start', {
        id: workflow,
        revision: 0,
      })
    ).status(),
  ).toBe(409)
  await administrator.command('workflow.submit', { id: workflow, revision: 0 })
  await administrator.command('workflow.start', { id: workflow, revision: 1 })
  expect(
    (
      await administrator.post('/api/v1/core/commands/workflow.approve', {
        id: workflow,
        revision: 2,
      })
    ).status(),
  ).toBe(403)
  const inbox = await staff.get('/api/v1/core/approvals')
  expect((await inbox.json()).data).toEqual(
    expect.arrayContaining([expect.objectContaining({ id: workflow })]),
  )
  await staff.command('workflow.approve', { id: workflow, revision: 2 })

  const task = await administrator.command('task.create', {
    title: 'Task ' + suffix,
    assigneeId: staffId,
    priority: 'high',
  })
  await staff.command('task.comment', { id: task, body: 'Task reviewed.' })
  await staff.command('task.status', { id: task, status: 'completed' })
  const notices = await staff.get('/api/v1/core/notifications')
  expect((await notices.json()).data).toEqual(
    expect.arrayContaining([expect.objectContaining({ task_id: task })]),
  )

  const inventoryPath = '/api/v1/inventory'
  async function inventory(action: string, data: object) {
    const response = await administrator.post(
      inventoryPath + '/commands/' + action,
      data,
    )
    expect(response.status()).toBe(200)
    return (await response.json()).data as { id: string; path?: string }
  }
  const { id: projectId } = await inventory('project.save', {
    name: 'Verification project ' + suffix,
    reference: 'TEST-' + suffix,
    status: 'active',
    confirmed: true,
  })
  const { id: propertyTypeId } = await inventory('type.save', {
    name: 'Verification type ' + suffix,
    active: true,
  })
  const { id: unit } = await inventory('unit.save', {
    projectId,
    propertyTypeId,
    reference: 'UNIT-' + suffix,
    unitNumber: 'A-1',
    askingPrice: '99999999999999.99',
  })
  const unitResponse = await administrator.get(
    inventoryPath + '/units?project=' + projectId,
  )
  expect((await unitResponse.json()).data).toEqual([
    expect.objectContaining({ id: unit, asking_price: '99999999999999.99' }),
  ])
  const reservePath = inventoryPath + '/commands/unit.reserve'
  const attempts = await Promise.all([
    administrator.post(reservePath, { id: unit }),
    administrator.post(reservePath, { id: unit }),
  ])
  expect(attempts.map((response) => response.status()).sort()).toEqual([
    200, 409,
  ])
  expect((await staff.post(reservePath, { id: unit })).status()).toBe(403)
  const totals = await administrator.get(
    inventoryPath + '/availability?project=' + projectId,
  )
  expect((await totals.json()).data).toEqual([
    expect.objectContaining({ reserved: 1, available: 0 }),
  ])

  const file = await inventory('document.prepare', {
    projectId,
    name: 'Verification.pdf',
    kind: 'document',
    mimeType: 'application/pdf',
  })
  if (!file.path) throw new Error('Expected a prepared storage path.')
  const storage = adminClient.storage.from('erp-private')
  const uploaded = await storage.upload(
    file.path,
    new Blob(['%PDF-1.4\n%%EOF'], { type: 'application/pdf' }),
  )
  expect(uploaded.error).toBeNull()
  await inventory('document.finalize', { id: file.id })
  expect((await storage.download(file.path)).error).toBeNull()

  const salesRole = await administrator.command('role.save', {
    name: 'Verification sales rep ' + suffix,
    permissions: ['sales.view', 'sales.edit'],
  })
  await administrator.command('role.assign', {
    staffId,
    roleId: salesRole,
    scope: 'assigned',
  })
  const leadResponse = await administrator.post(
    '/api/v1/sales/commands/lead.create',
    {
      fullName: 'Verification prospect',
      email: 'prospect-' + suffix + '@example.test',
      source: 'website',
      projectId,
    },
  )
  expect(leadResponse.status()).toBe(200)
  const leadId = (await leadResponse.json()).data.id as string
  const beforeAssignment = await staff.get('/api/v1/sales/leads?id=' + leadId)
  expect(beforeAssignment.status()).toBe(200)
  expect((await beforeAssignment.json()).data).toEqual([])
  const assigned = await administrator.post(
    '/api/v1/sales/commands/lead.assign',
    {
      id: leadId,
      representativeId: staffId,
    },
  )
  expect(assigned.status()).toBe(200)
  const afterAssignment = await staff.get('/api/v1/sales/leads?id=' + leadId)
  expect((await afterAssignment.json()).data).toEqual([
    expect.objectContaining({ id: leadId }),
  ])
  const bypass = await staff.post('/api/v1/sales/commands/lead.stage', {
    id: leadId,
    stage: 'contacted',
  })
  expect(bypass.status()).toBe(409)

  await administrator.command('staff.edit', {
    id: staffId,
    displayName: staffName,
    departmentId: staffDepartment,
    active: false,
  })
  expect((await staff.get('/api/v1/auth/session')).status()).toBe(403)
  expect((await staff.get('/api/v1/core/tasks')).status()).toBe(403)
})
