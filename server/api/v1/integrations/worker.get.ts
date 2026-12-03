import { getHeader, setResponseHeader } from 'h3'
import { ApiError, apiHandler } from '../../../core/api'
import { createSupabaseAdmin } from '../../../core/supabase'
import { equalSecret } from '../../../modules/integrations/security'
import { runIntegrations } from '../../../modules/integrations/worker'

export default apiHandler('integrations.worker', async (event) => {
  setResponseHeader(event, 'cache-control', 'private, no-store')
  const secret = process.env.HALL7_INTEGRATION_WORKER_SECRET
  if (
    !secret ||
    !equalSecret(getHeader(event, 'authorization') ?? '', 'Bearer ' + secret)
  ) {
    throw new ApiError('UNAUTHENTICATED')
  }
  return runIntegrations(createSupabaseAdmin(event).admin)
})
