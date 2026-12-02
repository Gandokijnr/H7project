import { apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { getStaffContext } from '../../../modules/core/database'

export default apiHandler('auth.session', async (event) => {
  const { user, supabase } = await requireUser(event)
  return { userId: user.id, ...(await getStaffContext(supabase)) }
})
