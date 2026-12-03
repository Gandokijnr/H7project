import { readBody } from 'h3'
import { integrationAdminInput } from '../../../../shared/validation/integrations'
import { apiHandler, ApiError } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('integrations.command', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.globalPermissions.includes('integrations.manage'))
    throw new ApiError('FORBIDDEN')
  const { action, ...data } = validateInput(
    integrationAdminInput,
    await readBody(event),
  )
  return databaseResult(
    await supabase.rpc('integration_admin', { action, data }),
  )
})
