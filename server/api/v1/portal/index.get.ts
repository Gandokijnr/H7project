import { apiHandler } from '../../../core/api'
import { databaseResult } from '../../../modules/core/database'
import { requireCustomer } from '../../../modules/portal/access'
export default apiHandler('portal.dashboard', async (event) => {
  const db = await requireCustomer(event)
  return databaseResult(await db.rpc('portal_dashboard'))
})
