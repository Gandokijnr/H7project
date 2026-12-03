import { getRouterParam } from 'h3'
import { hrCommands, type HrAction } from '../../../../../shared/validation/hr'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('hr.command', async (event) => {
  const action = getRouterParam(event, 'action') as HrAction
  if (!Object.hasOwn(hrCommands, action)) throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  await getStaffContext(supabase)
  const payload = await readInput(event, hrCommands[action])
  const file = action.startsWith('file.')
  const development =
    action.startsWith('development.') || action.startsWith('attendance.')
  const result = databaseResult(
    await supabase.rpc(
      file ? 'hr_file' : development ? 'hr_develop' : 'hr_execute',
      {
        action_name: action,
        payload,
      },
    ),
  )
  return file ? result : { id: result }
})
