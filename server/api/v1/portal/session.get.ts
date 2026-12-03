import { apiHandler } from '../../../core/api'
import { requireCustomer } from '../../../modules/portal/access'
export default apiHandler('portal.session', async (event) => {
  await requireCustomer(event)
  return { active: true }
})
