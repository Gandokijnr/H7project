import { getRouterParam } from 'h3'
import {
  commandSchemas,
  isCommand,
} from '../../../../../shared/validation/core'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('core.command', async (event) => {
  const action = getRouterParam(event, 'action') ?? ''
  if (!isCommand(action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, commandSchemas[action])
  const parameters = { action_name: action, payload }
  if (!databaseResult(await supabase.rpc('erp_authorize', parameters)))
    throw new ApiError('FORBIDDEN')
  return { id: databaseResult(await supabase.rpc('erp_execute', parameters)) }
})
