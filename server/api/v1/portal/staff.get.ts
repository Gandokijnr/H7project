import { getQuery } from 'h3'
import { z } from 'zod'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'
export default apiHandler('portal.staff.queue', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const query = validateInput(
    z.object({
      directory: z.literal('1').optional(),
      query: z.string().trim().max(160).optional(),
      customer: z.uuid().optional(),
    }),
    getQuery(event),
  )
  if (query.directory) {
    if (!context.globalPermissions.includes('portal.manage'))
      throw new ApiError('FORBIDDEN')
    return databaseResult(
      await supabase.rpc('portal_staff', {
        action_name: 'directory',
        data: query,
      }),
    )
  }
  return databaseResult(
    await supabase.rpc('portal_staff', { action_name: 'uploads' }),
  )
})
