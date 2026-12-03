import { apiHandler } from '../../../core/api'
import { parseRuntimeConfig } from '../../../core/config'
import { createSupabaseAdmin } from '../../../core/supabase'
import { databaseResult } from '../../../modules/core/database'

export default apiHandler('auth.bootstrap.status', async (event) => {
  const config = parseRuntimeConfig(useRuntimeConfig(event))
  const enabled = Boolean(
    config.adminSetupEmail && config.adminSetupCode && config.supabaseSecretKey,
  )
  if (!enabled) return { enabled: false, available: false }

  const { admin } = createSupabaseAdmin(event)
  const available = databaseResult(
    await admin.rpc('erp_admin_bootstrap_available'),
  )
  return {
    enabled: true,
    available,
    email: config.adminSetupEmail,
  }
})
