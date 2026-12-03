import { getRouterParam } from 'h3'
import {
  isSalesAction,
  salesCommands,
} from '../../../../../shared/validation/sales'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('sales.command', async (event) => {
  const action = getRouterParam(event, 'action') ?? ''
  if (!isSalesAction(action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, salesCommands[action])
  const parameters = { action_name: action, payload }
  if (!databaseResult(await supabase.rpc('sales_authorize', parameters)))
    throw new ApiError('FORBIDDEN')
  const result = await supabase.rpc('sales_execute', parameters)
  if (
    action === 'inspection.finish' &&
    'id' in payload &&
    result.error?.code === '23514'
  ) {
    const inspection = databaseResult(
      await supabase
        .from('sales_inspections')
        .select('status,scheduled_at')
        .eq('id', payload.id)
        .maybeSingle(),
    )
    if (
      inspection?.status === 'booked' &&
      Date.parse(inspection.scheduled_at) > Date.now()
    )
      throw new ApiError('INSPECTION_NOT_DUE')
    throw new ApiError('INSPECTION_STATE_CHANGED')
  }
  if (
    result.error?.code === '23505' &&
    (action === 'lead.create' || action === 'lead.edit')
  )
    throw new ApiError('DUPLICATE_LEAD')
  return { id: databaseResult(result) }
})
