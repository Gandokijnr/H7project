import { expect, test } from '@playwright/test'

test('shows assigned work and keeps administration out of staff navigation', async ({
  page,
}) => {
  const staffId = '8f000000-0000-4000-8000-000000000001'
  const taskId = '8f000000-0000-4000-8000-000000000002'
  const noticeId = '8f000000-0000-4000-8000-000000000003'
  const member = {
    id: staffId,
    display_name: 'Workspace test staff',
    department_id: null,
  }
  const createdAt = '2026-12-02T09:00:00Z'
  let taskStatus = 'open'
  let admin = false
  let readAt: string | null = null

  await page.addInitScript(
    ({ member }) => {
      sessionStorage.setItem(
        'sb-workspace-test-auth-token',
        JSON.stringify({
          access_token: 'synthetic-browser-test-session',
          refresh_token: 'synthetic-browser-test-refresh',
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          token_type: 'bearer',
          user: { id: member.id },
        }),
      )
    },
    { member },
  )

  await page.route('**/api/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    let data: unknown
    switch (path) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://workspace-test.example.test',
          key: 'sb_publishable_browser_test',
        }
        break
      case '/api/v1/auth/session':
        data = {
          profile: { ...member, active: true, manager_id: null },
          permissions: admin
            ? ['tasks.edit', 'staff.manage', 'finance.view']
            : ['tasks.edit'],
          globalPermissions: admin
            ? [
                'staff.manage',
                'finance.view',
                'roles.manage',
                'settings.manage',
              ]
            : [],
        }
        break
      case '/api/v1/core/tasks':
        data = [
          {
            id: taskId,
            title: 'Review site notes',
            assignee_id: staffId,
            priority: 'high',
            due_on: '2026-12-20',
            status: taskStatus,
            created_at: createdAt,
          },
        ]
        break
      case '/api/v1/core/directory':
        data = [member]
        break
      case '/api/v1/core/comments':
        data = []
        break
      case '/api/v1/reporting/me':
        data = {
          tasks: [
            { id: taskId, title: 'Review site notes', due_on: '2026-12-20' },
          ],
          approvals: [],
          notifications: [],
          leads: [],
          tickets: [],
          kpis: [],
        }
        break
      case '/api/v1/core/commands/task.status':
        expect(route.request().postDataJSON()).toEqual({
          id: taskId,
          status: 'completed',
        })
        taskStatus = 'completed'
        data = { id: taskId }
        break
      case '/api/v1/core/notifications':
        data = [
          {
            id: noticeId,
            kind: 'task_assigned',
            task_id: taskId,
            workflow_id: null,
            read_at: readAt,
            created_at: createdAt,
          },
        ]
        break
      case '/api/v1/core/commands/notification.read':
        expect(route.request().postDataJSON()).toEqual({ id: noticeId })
        readAt = createdAt
        data = { id: noticeId }
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({ json: { data, requestId: 'browser-test' } })
  })

  await page.goto('/workspace/tasks')
  await expect(
    page.getByRole('heading', { name: 'Assigned tasks' }),
  ).toBeVisible()
  const navigation = page.getByRole('navigation', { name: 'Workspace' })
  const dailyWork = navigation.getByRole('region', { name: 'Daily work' })
  await expect(
    dailyWork.getByText('Track and update your tasks.'),
  ).toBeVisible()
  await expect(
    navigation.getByRole('heading', { name: 'Reports and controls' }),
  ).toHaveCount(0)
  await expect(
    navigation.getByRole('link', { name: 'Approval inbox' }),
  ).toBeVisible()
  await expect(
    navigation.getByRole('link', { name: 'Staff accounts', exact: true }),
  ).toHaveCount(0)
  await expect(
    navigation.getByRole('link', { name: 'Roles and permissions' }),
  ).toHaveCount(0)
  await page.getByRole('button', { name: 'Menu', exact: true }).click()
  await expect(navigation).toBeHidden()

  await page.getByRole('button', { name: 'Review site notes' }).click()
  await page.getByRole('button', { name: 'Mark complete' }).click()
  await expect(page.getByText('Completed', { exact: true })).toBeVisible()
  await page.getByRole('link', { name: 'Notifications' }).click()
  await page.getByRole('button', { name: 'Mark as read' }).click()
  await expect(page.getByText('Read', { exact: true })).toBeVisible()
  await page.goto('/workspace/my-work')
  await expect(page.getByRole('heading', { name: 'My work' })).toBeVisible()
  await expect(page.getByText('Due 2026-12-20')).toBeVisible()
  await page.setViewportSize({ width: 390, height: 844 })
  await page.reload()
  const mobile = page.getByRole('navigation', {
    name: 'Mobile staff shortcuts',
  })
  await expect(mobile).toBeVisible()
  await expect(navigation).toBeHidden()
  await mobile.getByRole('link', { name: 'Tasks' }).click()
  await expect(
    page.getByRole('heading', { name: 'Assigned tasks' }),
  ).toBeVisible()
  admin = true
  await page.setViewportSize({ width: 1280, height: 900 })
  await page.reload()
  const people = navigation.getByRole('button', {
    name: 'People and organization',
  })
  const finance = navigation.getByRole('button', {
    name: 'Finance and documents',
  })
  const controls = navigation.getByRole('button', {
    name: 'Reports and controls',
  })
  await expect(
    navigation.getByRole('button', { name: 'Daily work' }),
  ).toHaveAttribute('aria-expanded', 'true')
  await people.click()
  await expect(
    navigation.getByRole('button', { name: 'Daily work' }),
  ).toHaveAttribute('aria-expanded', 'false')
  await expect(
    navigation
      .getByRole('region', { name: 'People and organization' })
      .getByRole('link', { name: 'Staff accounts' }),
  ).toBeVisible()
  await finance.click()
  await expect(people).toHaveAttribute('aria-expanded', 'false')
  await expect(
    navigation.getByRole('link', { name: 'Staff accounts' }),
  ).toBeHidden()
  await expect(
    navigation
      .getByRole('region', { name: 'Finance and documents' })
      .getByRole('link', { name: 'Finance' }),
  ).toBeVisible()
  await controls.focus()
  await controls.press('Enter')
  await expect(finance).toHaveAttribute('aria-expanded', 'false')
  await expect(
    navigation
      .getByRole('region', { name: 'Reports and controls' })
      .getByRole('link', { name: 'Roles and permissions' }),
  ).toBeVisible()
  await controls.click()
  await expect(controls).toHaveAttribute('aria-expanded', 'false')
})
