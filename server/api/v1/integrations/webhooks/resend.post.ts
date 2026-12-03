import { getHeader } from 'h3'
import { z } from 'zod'
import { ApiError, apiHandler } from '../../../../core/api'
import { createSupabaseAdmin } from '../../../../core/supabase'
import { validateInput } from '../../../../core/validation'
import { databaseResult } from '../../../../modules/core/database'
import {
  boundedIntegrationBody,
  integrationJson,
} from '../../../../modules/integrations/request'
import { checkResend } from '../../../../modules/integrations/security'

const delivery = z.object({
  type: z.string(),
  created_at: z.iso.datetime({ offset: true }),
  data: z.object({ email_id: z.string().max(160) }).optional(),
})
const outcomes = new Set([
  'email.sent',
  'email.delivered',
  'email.delivery_delayed',
  'email.bounced',
  'email.complained',
  'email.failed',
])

export default apiHandler('integrations.resend', async (event) => {
  const body = await boundedIntegrationBody(event)
  const id = getHeader(event, 'svix-id') ?? ''
  const secret = process.env.HALL7_RESEND_WEBHOOK_SECRET ?? ''
  if (
    !checkResend(
      secret,
      id,
      getHeader(event, 'svix-timestamp') ?? '',
      body,
      getHeader(event, 'svix-signature') ?? '',
    )
  )
    throw new ApiError('UNAUTHENTICATED')
  const input = validateInput(delivery, integrationJson(body))
  if (outcomes.has(input.type) && input.data) {
    databaseResult(
      await createSupabaseAdmin(event).admin.rpc('integration_delivery', {
        event_id: id,
        external_id: input.data.email_id,
        outcome: input.type,
        occurred_at: input.created_at,
      }),
    )
  }
  return { received: true }
})
