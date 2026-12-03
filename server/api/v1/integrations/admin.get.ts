import { setResponseHeader } from 'h3'
import { apiHandler, ApiError } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { databaseResult, getStaffContext } from '../../../modules/core/database'
import { providerStatus } from '../../../modules/integrations/providers'

export default apiHandler('integrations.status', async (event) => {
  setResponseHeader(event, 'cache-control', 'private, no-store')
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.globalPermissions.includes('integrations.manage'))
    throw new ApiError('FORBIDDEN')
  return {
    ...databaseResult(
      await supabase.rpc('integration_admin', { action: 'status' }),
    ),
    providers: providerStatus(),
  }
})
