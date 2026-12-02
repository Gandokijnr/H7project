import { apiHandler } from '../../../core/api'
import { parseRuntimeConfig } from '../../../core/config'

export default apiHandler('auth.config', (event) => {
  const { supabaseUrl, supabasePublishableKey } = parseRuntimeConfig(
    useRuntimeConfig(event),
  )
  return { url: supabaseUrl, key: supabasePublishableKey }
})
