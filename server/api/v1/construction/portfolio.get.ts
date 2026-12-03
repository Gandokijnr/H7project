import { getQuery } from 'h3'
import { paginationSchema } from '../../../../shared/validation/common'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('construction.portfolio', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.permissions.includes('construction.view'))
    throw new ApiError('FORBIDDEN')
  const { page, pageSize } = validateInput(paginationSchema, getQuery(event))
  const from = (page - 1) * pageSize
  return databaseResult(
    await supabase
      .rpc('construction_portfolio')
      .range(from, from + pageSize - 1),
  )
})
