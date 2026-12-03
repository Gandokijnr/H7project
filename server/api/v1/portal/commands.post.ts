import { portalCommand } from '../../../../shared/validation/portal'
import { apiHandler } from '../../../core/api'
import { readInput } from '../../../core/validation'
import { databaseResult } from '../../../modules/core/database'
import {
  approvedSigningUrl,
  requireCustomer,
} from '../../../modules/portal/access'
export default apiHandler('portal.command', async (event) => {
  const db = await requireCustomer(event)
  const { action, ...data } = await readInput(event, portalCommand)
  const result = databaseResult(
    await db.rpc('portal_command', { action_name: action, data }),
  )
  if (action === 'sign') return { url: approvedSigningUrl(result.url) }
  return result
})
