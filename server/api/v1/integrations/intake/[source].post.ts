import { getHeader, getRouterParam } from 'h3'
import {
  calendarEvent,
  intakeSource,
  leadEvent,
  signingEvent,
} from '../../../../../shared/validation/integrations'
import { ApiError, apiHandler } from '../../../../core/api'
import { createSupabaseAdmin } from '../../../../core/supabase'
import { validateInput } from '../../../../core/validation'
import { databaseResult } from '../../../../modules/core/database'
import {
  boundedIntegrationBody,
  integrationJson,
} from '../../../../modules/integrations/request'
import { checkIntake } from '../../../../modules/integrations/security'

export default apiHandler('integrations.intake', async (event) => {
  const source = validateInput(intakeSource, getRouterParam(event, 'source'))
  const body = await boundedIntegrationBody(event)
  const secret = process.env['HALL7_INTAKE_' + source.toUpperCase() + '_SECRET']
  if (
    !secret ||
    !checkIntake(
      secret,
      getHeader(event, 'x-hall7-timestamp') ?? '',
      body,
      getHeader(event, 'x-hall7-signature') ?? '',
    )
  )
    throw new ApiError('UNAUTHENTICATED')
  const input = integrationJson(body)
  const { eventId, ...data } =
    source === 'operations'
      ? validateInput(calendarEvent, input)
      : source === 'signing'
        ? validateInput(signingEvent, input)
        : validateInput(leadEvent, input)
  const status = databaseResult(
    await createSupabaseAdmin(event).admin.rpc('integration_intake', {
      source_key: source,
      event_id: eventId,
      data,
    }),
  )
  if (status === 'limited') throw new ApiError('RATE_LIMITED')
  return { status }
})
