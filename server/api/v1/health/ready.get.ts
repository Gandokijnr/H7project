import { ApiError, apiHandler } from '../../../core/api'
import { createSupabaseClient } from '../../../core/supabase'

export default apiHandler('health.ready', async (event) => {
  const { data, error } = await createSupabaseClient(event).rpc('erp_mvp_ready')
  if (error || data !== true) throw new ApiError('UNAVAILABLE')
  return { status: 'ready' as const }
})
