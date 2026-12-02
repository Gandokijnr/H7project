import { salesImport } from '../../../../shared/validation/sales'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { readInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'
import { parseLeadCsv } from '../../../modules/sales/csv'

export default apiHandler('sales.import', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.permissions.includes('sales.create'))
    throw new ApiError('FORBIDDEN')
  const { csv } = await readInput(event, salesImport)
  const result = await supabase.rpc('sales_import', { rows: parseLeadCsv(csv) })
  if (result.error?.code === '23505') throw new ApiError('DUPLICATE_LEAD')
  return { imported: databaseResult(result) }
})
