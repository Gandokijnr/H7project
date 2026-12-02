import { getQuery, getRouterParam } from 'h3'
import {
  financeAccess,
  financeQuery,
} from '../../../../shared/validation/finance'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const resources = {
  purchases: [
    'finance_purchase_details',
    'id,customer_id,project_id,unit_id,representative_id,created_by,snapshot,status,purchased_on,payment_terms,agreed_price::text,discount::text,workflow_id,review_status',
    'purchased_on',
  ],
  balances: [
    'finance_balances',
    'id,customer_id,project_id,unit_id,snapshot,agreed_price::text,approved_discount::text,contracted::text,verified::text,gross::text,refunded::text,reversed::text,outstanding::text,credit::text,overdue::text,completion::text',
    'purchased_on',
  ],
  installments: [
    'finance_installments',
    'id,position,label,kind,due_on,expected::text',
    'position',
    'purchase_id',
  ],
  'installment-balances': [
    'finance_installment_balances',
    'id,position,label,kind,due_on,expected::text,collected::text,outstanding::text,overdue',
    'due_on',
    'purchase_id',
  ],
  invoices: [
    'finance_invoice_balances',
    'id,purchase_id,installment_id,number,issued_on,due_on,status,collection_status,amount::text,outstanding::text,lines,snapshot',
    'issued_on',
    'purchase_id',
  ],
  payments: [
    'finance_payment_details',
    'id,purchase_id,original_id,kind,amount::text,paid_on,method_id,reference,reason,status,workflow_id,recorded_by,verified_by,review_status,can_post',
    'paid_on',
    'purchase_id',
  ],
  receipts: [
    'finance_receipts',
    'id,payment_id,number,version,issuer_name,snapshot,created_at',
    'version',
    'payment_id',
  ],
  evidence: ['finance_evidence', 'id,name,payment_id', 'id', 'payment_id'],
  methods: ['finance_methods', 'id,name,active', 'name'],
  settings: [
    'finance_settings',
    'contract_version_id,payment_version_id',
    'id',
  ],
} as const

export default apiHandler('finance.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!financeAccess.some((code) => context.permissions.includes(code)))
    throw new ApiError('FORBIDDEN')
  const resource = getRouterParam(event, 'resource') ?? ''
  const { page, pageSize, id, parent, project, customer, unit, from, to } =
    validateInput(financeQuery, getQuery(event))
  const start = (page - 1) * pageSize
  const end = start + pageSize - 1
  if (resource === 'dashboard')
    return databaseResult(
      await supabase.rpc('finance_dashboard', {
        project_key: project ?? null,
        from_date: from ?? null,
        to_date: to ?? null,
      }),
    )
  if (resource === 'customers' || resource === 'units') {
    if (!context.permissions.includes('finance.manage'))
      throw new ApiError('FORBIDDEN')
    return databaseResult(
      await supabase
        .rpc(resource === 'customers' ? 'finance_customers' : 'finance_units')
        .range(start, end),
    )
  }
  if (resource === 'history') {
    if (!parent) throw new ApiError('INVALID_INPUT')
    return databaseResult(
      await supabase
        .rpc('finance_history', { purchase_key: parent })
        .range(start, end),
    )
  }
  if (!Object.hasOwn(resources, resource)) throw new ApiError('NOT_FOUND')
  const [table, columns, order, parentColumn] =
    resources[resource as keyof typeof resources]
  let query = supabase.from(table).select(columns)
  if (parentColumn) {
    if (!parent) throw new ApiError('INVALID_INPUT')
    query = query.eq(parentColumn, parent)
  }
  if (id) query = query.eq('id', id)
  if (resource === 'purchases' || resource === 'balances') {
    if (customer) query = query.eq('customer_id', customer)
    if (unit) query = query.eq('unit_id', unit)
    if (project) query = query.eq('project_id', project)
  }
  query = query.order(order, {
    ascending: ['name', 'position', 'due_on', 'id'].includes(order),
  })
  if (order !== 'id') query = query.order('id')
  return databaseResult(await query.range(start, end))
})
