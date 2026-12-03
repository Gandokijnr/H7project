import { expect, test } from '@playwright/test'

test('manages a portfolio project, property types and visible availability', async ({
  page,
}) => {
  const id = (end: string) => '9a000000-0000-4000-8000-00000000000' + end
  const member = {
    id: id('1'),
    display_name: 'Inventory test administrator',
    department_id: null,
  }
  const projectId = id('2')
  const typeId = id('3')
  const unitId = id('4')
  const permission = [
    'projects.view',
    'projects.create',
    'projects.manage',
    'inventory.manage',
    'property_types.manage',
    'construction.view',
    'construction.manage',
  ]
  let project: Record<string, unknown> | undefined
  let propertyType: Record<string, unknown> | undefined
  let unit: Record<string, unknown> | undefined
  let constructionInitialized = false
  const createdAt = '2026-12-02T09:00:00Z'

  await page.addInitScript(
    ({ member }) => {
      sessionStorage.setItem(
        'sb-inventory-test-auth-token',
        JSON.stringify({
          access_token: 'synthetic-inventory-session',
          refresh_token: 'synthetic-inventory-refresh',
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
          url: 'https://inventory-test.example.test',
          key: 'sb_publishable_inventory_test',
        }
        break
      case '/api/v1/auth/session':
        data = {
          profile: { ...member, active: true, manager_id: null },
          permissions: permission,
          globalPermissions: permission,
        }
        break
      case '/api/v1/core/directory':
        data = [member]
        break
      case '/api/v1/construction/portfolio':
      case '/api/v1/construction/milestones':
      case '/api/v1/construction/defects':
      case '/api/v1/construction/submissions':
      case '/api/v1/construction/files':
      case '/api/v1/construction/policy':
      case '/api/v1/construction/plan':
        data = []
        break
      case '/api/v1/construction/stages':
        data = constructionInitialized
          ? [{ id: id('5'), name: 'Setting Out', position: 1 }]
          : []
        break
      case '/api/v1/construction/summary':
        data = {
          progress: null,
          upcoming: 0,
          delayed: 0,
          pending_reports: 0,
          open_defects: 0,
          stage_progress: {},
          building_progress: {},
          unit_progress: {},
        }
        break
      case '/api/v1/construction/commands/plan.setup':
        expect(route.request().postDataJSON()).toEqual({
          projectId,
          versionId: null,
        })
        constructionInitialized = true
        data = { id: projectId }
        break
      case '/api/v1/inventory/projects':
        data = project ? [project] : []
        break
      case '/api/v1/inventory/availability':
        data = project
          ? [
              {
                project_id: projectId,
                available: unit?.status === 'available' ? 1 : 0,
                reserved: unit?.status === 'reserved' ? 1 : 0,
                sold: 0,
                unavailable: 0,
              },
            ]
          : []
        break
      case '/api/v1/inventory/types':
        data = propertyType ? [propertyType] : []
        break
      case '/api/v1/inventory/units':
        data = unit ? [unit] : []
        break
      case '/api/v1/inventory/activity':
      case '/api/v1/inventory/files':
      case '/api/v1/inventory/reservations':
        data = []
        break
      case '/api/v1/inventory/commands/type.save':
        expect(route.request().postDataJSON()).toMatchObject({
          name: 'Duplexes',
          active: true,
        })
        propertyType = { id: typeId, name: 'Duplexes', active: true }
        data = { id: typeId }
        break
      case '/api/v1/inventory/commands/project.save':
        if (project) {
          expect(route.request().postDataJSON()).toMatchObject({
            id: projectId,
            name: 'Updated Development',
            reference: 'TEST-PROJECT',
          })
          project.name = 'Updated Development'
          data = { id: projectId }
          break
        }
        expect(route.request().postDataJSON()).toMatchObject({
          name: 'Test Development',
          reference: 'TEST-PROJECT',
        })
        project = {
          id: projectId,
          reference: 'TEST-PROJECT',
          name: 'Test Development',
          status: 'active',
          confirmed: false,
          created_at: createdAt,
        }
        data = { id: projectId }
        break
      case '/api/v1/inventory/commands/unit.save':
        expect(route.request().postDataJSON()).toMatchObject({
          projectId,
          propertyTypeId: typeId,
          askingPrice: '99999999999999.99',
        })
        unit = {
          id: unitId,
          project_id: projectId,
          reference: 'U-1',
          unit_number: '1',
          property_type_id: typeId,
          asking_price: '99999999999999.99',
          status: 'available',
          bedrooms: null,
        }
        data = { id: unitId }
        break
      case '/api/v1/inventory/commands/unit.reserve':
        expect(route.request().postDataJSON()).toMatchObject({
          id: unitId,
          expiresAt: null,
        })
        if (unit) unit.status = 'reserved'
        data = { id: unitId }
        break
      default:
        await route.fulfill({ status: 404 })
        return
    }
    await route.fulfill({ json: { data, requestId: 'inventory-browser-test' } })
  })

  await page.goto('/workspace/property-types')
  await page.getByRole('button', { name: 'Create property type' }).click()
  await page.getByLabel('Type name').fill('Duplexes')
  await page.getByRole('button', { name: 'Save property type' }).click()
  await expect(page.getByText('Property type saved.')).toBeVisible()
  await expect(page.getByText('Duplexes', { exact: true })).toBeVisible()

  await page
    .getByRole('link', { name: 'Projects and inventory', exact: true })
    .click()
  await page.getByRole('button', { name: 'Create project' }).click()
  await page.getByLabel('Project name').fill('Test Development')
  await page.getByLabel('Unique reference').fill('TEST-PROJECT')
  await page.getByRole('button', { name: 'Save project' }).click()
  await expect(
    page.getByRole('heading', { name: 'Test Development' }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Back to portfolio' }).click()
  await page
    .getByRole('button', { name: 'Edit project Test Development' })
    .click()
  await expect(page.getByLabel('Project name')).toBeFocused()
  await expect(page.getByLabel('Project name')).toHaveValue('Test Development')
  await page.getByLabel('Project name').fill('Updated Development')
  await page.getByRole('button', { name: 'Save project' }).click()
  await expect(
    page.getByRole('heading', { name: 'Updated Development' }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Create unit' }).click()
  await page.getByLabel('Unique reference').fill('U-1')
  await page.getByLabel('Unit number', { exact: true }).fill('1')
  await page
    .getByRole('combobox', { name: 'Property type', exact: true })
    .last()
    .selectOption(typeId)
  await page.getByLabel('Asking price (NGN)').fill('99999999999999.99')
  await page.getByRole('button', { name: 'Save unit' }).click()
  await expect(page.getByRole('heading', { name: 'Unit U-1' })).toBeVisible()
  await expect(
    page.getByText('₦99,999,999,999,999.99', { exact: true }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Reserve unit' }).click()
  await expect(page.getByText('Availability updated.')).toBeVisible()
  await expect(
    page.getByText('Reserved', { exact: true }).first(),
  ).toBeVisible()
  await expect(
    page.getByRole('button', { name: 'Cancel reservation' }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Construction', exact: true }).click()
  await page.getByRole('button', { name: 'Initialize standard stages' }).click()
  await expect(
    page.getByText('1. Setting Out · —', { exact: true }),
  ).toBeVisible()
  await page.getByRole('button', { name: 'Files', exact: true }).click()
  await expect(
    page.getByRole('heading', { name: 'Construction document repository' }),
  ).toBeVisible()
})
