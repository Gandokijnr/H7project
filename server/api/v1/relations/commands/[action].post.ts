import { getRouterParam } from 'h3'
import {
  relationsCommands,
  relationsManagers,
  type RelationsAction,
} from '../../../../../shared/validation/relations'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('relations.command', async (event) => {
  const action = getRouterParam(event, 'action') as RelationsAction
  if (!Object.hasOwn(relationsCommands, action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const permission = relationsManagers.has(action)
    ? 'relations.manage'
    : 'relations.edit'
  if (!context.permissions.includes(permission)) throw new ApiError('FORBIDDEN')
  const payload = await readInput(event, relationsCommands[action])
  return {
    id: databaseResult(
      await supabase.rpc('relations_execute', { action_name: action, payload }),
    ),
  }
})
