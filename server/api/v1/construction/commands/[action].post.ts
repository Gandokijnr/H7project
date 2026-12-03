import { getRouterParam } from 'h3'
import {
  constructionCommands,
  type ConstructionAction,
} from '../../../../../shared/validation/construction'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { readInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'

export default apiHandler('construction.command', async (event) => {
  const action = getRouterParam(event, 'action') as ConstructionAction
  if (!Object.hasOwn(constructionCommands, action))
    throw new ApiError('NOT_FOUND')
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const permission =
    action === 'submission.finalize' || action === 'handover.complete'
      ? 'construction.approve'
      : [
            'plan.setup',
            'stage.save',
            'milestone.save',
            'handover.policy',
          ].includes(action)
        ? 'construction.manage'
        : 'construction.record'
  if (!context.permissions.includes(permission)) throw new ApiError('FORBIDDEN')
  const payload = await readInput(event, constructionCommands[action])
  const rpc = action.startsWith('file.')
    ? 'construction_file'
    : action.startsWith('handover.')
      ? 'construction_handover'
      : 'construction_execute'
  const result = databaseResult(
    await supabase.rpc(rpc, { action_name: action, payload }),
  )
  return action.startsWith('file.') ? result : { id: result }
})
