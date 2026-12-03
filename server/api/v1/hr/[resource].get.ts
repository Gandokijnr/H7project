import { getQuery, getRouterParam } from 'h3'
import { hrQuery } from '../../../../shared/validation/hr'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const resources = {
  'development-templates': ['hr_development_templates', 'id', null, null],
  development: ['hr_development', 'id', 'employee_id', null],
  'attendance-methods': ['hr_attendance_methods', 'id', null, null],
  attendance: ['hr_attendance', 'id', 'employee_id', null],
  employees: ['hr_employees', 'id', null, null],
  private: ['hr_employee_private', 'employee_id', 'employee_id', null],
  settings: ['hr_settings', 'singleton', null, null],
  'leave-types': ['hr_leave_types', 'id', null, null],
  balances: ['hr_leave_balances', 'entitlement_year', 'employee_id', null],
  leave: ['hr_leave', 'id', 'employee_id', null],
  categories: ['hr_policy_categories', 'id', null, null],
  policies: ['hr_policies', 'id', null, null],
  versions: ['hr_policy_versions', 'id', null, 'policy_id'],
  acknowledgments: ['hr_acknowledgments', 'id', 'employee_id', null],
  checklists: ['hr_checklists', 'id', null, null],
  processes: ['hr_processes', 'id', 'employee_id', null],
  items: ['hr_process_items', 'id', null, 'process_id'],
  interviews: ['hr_exit_interviews', 'process_id', 'employee_id', null],
  discipline: ['hr_discipline', 'id', 'employee_id', null],
  files: ['hr_employee_files', 'id', 'employee_id', 'case_id'],
} as const
export default apiHandler('hr.list', async (event) => {
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const name = getRouterParam(event, 'resource') ?? ''
  if (name === 'dashboard')
    return databaseResult(await supabase.rpc('hr_dashboard'))
  if (!Object.hasOwn(resources, name)) throw new ApiError('NOT_FOUND')
  const { employee, parent, page, pageSize } = validateInput(
    hrQuery,
    getQuery(event),
  )
  const [table, order, employeeColumn, parentColumn] =
    resources[name as keyof typeof resources]
  let query = supabase.from(table).select('*')
  if (employee && employeeColumn) query = query.eq(employeeColumn, employee)
  if (parent && parentColumn) query = query.eq(parentColumn, parent)
  if (name === 'balances')
    query = query.order('employee_id').order('leave_type_id')
  const start = (page - 1) * pageSize
  return databaseResult(
    await query.order(order).range(start, start + pageSize - 1),
  )
})
