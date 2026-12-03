import { getQuery, getRouterParam } from 'h3'
import {
  adminAccess,
  adminQuery,
} from '../../../../shared/validation/administration'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const resources = {
  'kyc-types': ['admin_kyc_types', '*', 'name'],
  kyc: ['admin_kyc_files', '*', 'uploaded_at', 'customer_id'],
  templates: ['admin_templates', '*', 'name'],
  versions: ['admin_template_versions', '*', 'created_at'],
  documents: ['admin_document_details', '*', 'created_at', 'customer_id'],
  rules: [
    'admin_allocation_rules',
    'project_id,minimum_paid_percent::text,require_kyc,workflow_version_id',
    'project_id',
  ],
  allocations: ['admin_allocation_details', '*', 'created_at', 'customer_id'],
  handovers: ['admin_handovers', '*', 'created_at', 'allocation_id'],
} as const

export default apiHandler('administration.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!adminAccess.some((code) => context.permissions.includes(code)))
    throw new ApiError('FORBIDDEN')
  const resource = getRouterParam(event, 'resource') ?? ''
  const { page, pageSize, id, parent } = validateInput(
    adminQuery,
    getQuery(event),
  )
  const start = (page - 1) * pageSize
  const end = start + pageSize - 1
  if (resource === 'customers')
    return databaseResult(
      await supabase.rpc('admin_customers').range(start, end),
    )
  if (resource === 'dashboard')
    return databaseResult(await supabase.rpc('admin_dashboard'))
  if (resource === 'portfolio' || resource === 'history') {
    if (!parent) throw new ApiError('INVALID_INPUT')
    if (resource === 'history')
      return databaseResult(
        await supabase
          .rpc('admin_history', { customer_key: parent })
          .range(start, end),
      )
    const portfolio = databaseResult(
      await supabase.rpc('admin_portfolio', { customer_key: parent }),
    )
    if (!portfolio) throw new ApiError('NOT_FOUND')
    return portfolio
  }
  if (!Object.hasOwn(resources, resource)) throw new ApiError('NOT_FOUND')
  const [table, columns, order, parentColumn] =
    resources[resource as keyof typeof resources]
  let query = supabase.from(table).select(columns)
  if (parentColumn) {
    if (!parent) throw new ApiError('INVALID_INPUT')
    query = query.eq(parentColumn, parent)
  }
  if (id) query = query.eq(resource === 'rules' ? 'project_id' : 'id', id)
  query = query.order(order, {
    ascending: order === 'name' || order === 'project_id',
  })
  if (resource !== 'rules') query = query.order('id')
  return databaseResult(await query.range(start, end))
})
