import { getRouterParam } from 'h3'
import {
  financeCommands,
  isFinanceAction,
} from '../../../../../shared/validation/finance'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('finance.command', async (event) => {
  const action = getRouterParam(event, 'action') ?? ''
  if (!isFinanceAction(action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, financeCommands[action])
  const parameters = { action_name: action, payload }
  if (!databaseResult(await supabase.rpc('finance_authorize', parameters)))
    throw new ApiError('FORBIDDEN')
  return databaseResult(await supabase.rpc('finance_execute', parameters))
})
