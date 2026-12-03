import { getQuery, getRouterParam } from 'h3'
import { relationsQuery } from '../../../../shared/validation/relations'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const resources = {
  tickets: ['relations_tickets', 'created_at', 'customer_id'],
  communications: ['relations_communications', 'occurred_at', 'customer_id'],
  escalations: ['relations_escalations', 'created_at', 'ticket_id'],
  surveys: ['relations_surveys', 'submitted_at', 'customer_id'],
  categories: ['relations_categories', 'name', null],
  rules: ['relations_rules', 'id', null],
  questionnaires: ['relations_questionnaires', 'name', null],
  attachments: ['relations_ticket_documents', 'document_id', 'ticket_id'],
  history: ['relations_ticket_history', 'created_at', 'ticket_id'],
} as const

export default apiHandler('relations.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.permissions.includes('relations.view'))
    throw new ApiError('FORBIDDEN')
  const resource = getRouterParam(event, 'resource') ?? ''
  const { parent, page, pageSize } = validateInput(
    relationsQuery,
    getQuery(event),
  )
  const from = (page - 1) * pageSize
  const to = from + pageSize - 1
  if (resource === 'dashboard')
    return databaseResult(await supabase.rpc('relations_dashboard'))
  if (resource === 'customers')
    return databaseResult(
      await supabase.rpc('relations_customers').range(from, to),
    )
  if (resource === 'properties') {
    if (!parent) throw new ApiError('INVALID_INPUT')
    return databaseResult(
      await supabase
        .rpc('relations_properties', { customer_key: parent })
        .range(from, to),
    )
  }
  if (!Object.hasOwn(resources, resource)) throw new ApiError('NOT_FOUND')
  const [table, order, key] = resources[resource as keyof typeof resources]
  if (key && !parent && resource !== 'tickets')
    throw new ApiError('INVALID_INPUT')
  let query = supabase.from(table).select('*')
  if (key && parent) query = query.eq(key, parent)
  query = query.order(order, { ascending: order === 'name' })
  if (order !== 'id' && resource !== 'attachments') query = query.order('id')
  return databaseResult(await query.range(from, to))
})
