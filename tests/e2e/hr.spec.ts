import { expect, test } from '@playwright/test'

test('creates an employee without an ERP login and keeps confidential controls scoped', async ({
  page,
}) => {
  const staffId = 'd9500000-0000-4000-8000-000000000001'
  const departmentId = 'd9500000-0000-4000-8000-000000000002'
  const employeeId = 'd9500000-0000-4000-8000-000000000003'
  const permissions = ['hr.view', 'hr.manage']
  const member = {
    id: staffId,
    display_name: 'HR test operator',
    department_id: departmentId,
    active: true,
  }
  let employee: Record<string, unknown> | undefined
  await page.addInitScript(
    ({ staffId }) =>
      sessionStorage.setItem(
        'sb-hr-test-auth-token',
        JSON.stringify({
          access_token: 'synthetic-hr-session',
          refresh_token: 'synthetic-hr-renewal',
          token_type: 'bearer',
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          user: { id: staffId },
        }),
      ),
    { staffId },
  )
  await page.route('**/api/v1/**', async (route) => {
    const path = new URL(route.request().url()).pathname
    let data: unknown = []
    switch (path) {
      case '/api/v1/auth/config':
        data = {
          url: 'https://hr-test.example.test',
          key: 'sb_publishable_hr_test',
        }
        break
      case '/api/v1/auth/session':
        data = { profile: member, permissions, globalPermissions: permissions }
        break
      case '/api/v1/core/directory':
        data = [member]
        break
      case '/api/v1/core/departments':
        data = [{ id: departmentId, name: 'Human Resources' }]
        break
      case '/api/v1/hr/employees':
        data = employee ? [employee] : []
        break
      case '/api/v1/hr/commands/employee.save': {
        const payload = route.request().postDataJSON()
        expect(payload).toMatchObject({
          reference: 'EMP-UAT',
          fullName: 'Offline employee',
          departmentId,
          staffId: null,
        })
        employee = {
          id: employeeId,
          reference: payload.reference,
          full_name: payload.fullName,
          department_id: departmentId,
          staff_id: null,
          manager_id: null,
          designation: payload.designation,
          employment_type: payload.employmentType,
          started_on: payload.startedOn,
          status: 'active',
        }
        data = { id: employeeId }
        break
      }
    }
    await route.fulfill({ json: { data, requestId: 'hr-browser-fixture' } })
  })
  await page.goto('/workspace/hr')
  await page.getByRole('button', { name: 'Add employee' }).click()
  await page.getByLabel('Employee reference').fill('EMP-UAT')
  await page.getByLabel('Full name', { exact: true }).fill('Offline employee')
  await page
    .getByRole('combobox', { name: 'Department', exact: true })
    .selectOption(departmentId)
  await page.getByLabel('Designation', { exact: true }).fill('Site Coordinator')
  await page.getByLabel('Employment type', { exact: true }).fill('Full time')
  await page.getByLabel('Employment start', { exact: true }).fill('2026-10-01')
  await page.getByRole('button', { name: 'Create employee' }).click()
  await expect(
    page.getByRole('heading', { name: 'Offline employee', exact: true }),
  ).toBeVisible()
  await expect(page.getByText('ERP account · No linked login')).toBeVisible()
  await expect(
    page.getByRole('heading', { name: 'Confidential contact details' }),
  ).toHaveCount(0)
  await page.getByRole('button', { name: 'Leave', exact: true }).click()
  await expect(
    page.getByRole('heading', { name: 'Leave calendar' }),
  ).toBeVisible()
})
