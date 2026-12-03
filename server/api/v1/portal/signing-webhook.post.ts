import { getHeader } from 'h3'
import { signingResult } from '../../../../shared/validation/portal'
import { ApiError, apiHandler } from '../../../core/api'
import { createSupabaseAdmin } from '../../../core/supabase'
import { validateInput } from '../../../core/validation'
import { databaseResult } from '../../../modules/core/database'
import {
  boundedIntegrationBody,
  integrationJson,
} from '../../../modules/integrations/request'
import { checkIntake } from '../../../modules/integrations/security'

export default apiHandler('portal.signing.completed', async (event) => {
  const body = await boundedIntegrationBody(event)
  if (
    !checkIntake(
      process.env.HALL7_PORTAL_SIGNING_SECRET ?? '',
      getHeader(event, 'x-hall7-timestamp') ?? '',
      body,
      getHeader(event, 'x-hall7-signature') ?? '',
    )
  )
    throw new ApiError('UNAUTHENTICATED')
  const input = validateInput(signingResult, integrationJson(body))
  databaseResult(
    await createSupabaseAdmin(event).admin.rpc('portal_signing_completed', {
      record_key: input.id,
      digest: input.digest,
      evidence: input.evidence,
    }),
  )
  return { received: true }
})
