import { getRouterParam } from 'h3'
import {
  inventoryCommands,
  isInventoryAction,
} from '../../../../../shared/validation/inventory'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('inventory.command', async (event) => {
  const action = getRouterParam(event, 'action') ?? ''
  if (!isInventoryAction(action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, inventoryCommands[action])
  const parameters = { action_name: action, payload }
  if (!databaseResult(await supabase.rpc('inventory_authorize', parameters)))
    throw new ApiError('FORBIDDEN')
  return databaseResult(await supabase.rpc('inventory_execute', parameters))
})
