import { getRouterParam } from 'h3'
import {
  adminCommands,
  isAdminAction,
} from '../../../../../shared/validation/administration'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('administration.command', async (event) => {
  const action = getRouterParam(event, 'action') ?? ''
  if (!isAdminAction(action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, adminCommands[action])
  const parameters = { action_name: action, payload }
  if (!databaseResult(await supabase.rpc('admin_authorize', parameters)))
    throw new ApiError('FORBIDDEN')
  return databaseResult(await supabase.rpc('admin_execute', parameters))
})
