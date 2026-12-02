import { getQuery, getRouterParam } from 'h3'
import { salesAccess, salesQuery } from '../../../../shared/validation/sales'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const tables = {
  leads: [
    'sales_leads',
    'id,full_name,phone,email,source,project_id,property_type_id,unit_id,budget::text,estimated_value::text,representative_id,score,criterion_ids,stage,follow_up_at,last_contacted_at,notes,created_at,stage_at',
    'created_at',
  ],
  activities: ['sales_activity', '*', 'created_at', 'lead_id'],
  inspections: ['sales_inspections', '*', 'scheduled_at'],
  criteria: ['sales_criteria', '*', 'name'],
  settings: ['sales_settings', '*', 'id'],
  probabilities: ['sales_forecast_probabilities', '*', 'stage'],
  offers: [
    'sales_offers',
    'id,lead_id,unit_id,workflow_id,created_at,workflow_instances(status)',
    'created_at',
    'lead_id',
  ],
  customers: ['sales_customers', '*', 'created_at'],
  properties: [
    'sales_customer_properties',
    'customer_id,unit_id,created_at,property_units(reference)',
    'created_at',
    'customer_id',
  ],
} as const

export default apiHandler('sales.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!salesAccess.some((code) => context.permissions.includes(code)))
    throw new ApiError('FORBIDDEN')
  const resource = getRouterParam(event, 'resource') ?? ''
  if (resource === 'dashboard')
    return databaseResult(await supabase.rpc('sales_dashboard'))
  if (!Object.hasOwn(tables, resource)) throw new ApiError('NOT_FOUND')
  const { page, pageSize, id, parent, stage, source, upcoming } = validateInput(
    salesQuery,
    getQuery(event),
  )
  const [table, columns, order, parentColumn] =
    tables[resource as keyof typeof tables]
  let query = supabase.from(table).select(columns)
  if (id && ['leads', 'customers'].includes(resource))
    query = query.eq('id', id)
  if (parentColumn) {
    if (!parent) throw new ApiError('INVALID_INPUT')
    query = query.eq(parentColumn, parent)
  }
  if (resource === 'leads') {
    if (stage) query = query.eq('stage', stage)
    if (source) query = query.eq('source', source)
  }
  if ((resource === 'inspections' || resource === 'customers') && parent)
    query = query.eq('lead_id', parent)
  if (resource === 'inspections' && upcoming)
    query = query
      .eq('status', 'booked')
      .gte('scheduled_at', new Date().toISOString())
  query = query.order(order, { ascending: !['created_at'].includes(order) })
  if (resource === 'properties') query = query.order('unit_id')
  else if (!['settings', 'probabilities'].includes(resource))
    query = query.order('id')
  const from = (page - 1) * pageSize
  return databaseResult(await query.range(from, from + pageSize - 1))
})
