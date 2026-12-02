import { apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('auth.claim', async (event) => {
  const { supabase } = await requireUser(event)
  databaseResult(await supabase.rpc('erp_claim_invitation'))
  return getStaffContext(supabase)
})
