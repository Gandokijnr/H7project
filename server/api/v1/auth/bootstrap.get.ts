import { ApiError, apiHandler } from '../../../core/api'
import { parseRuntimeConfig } from '../../../core/config'
import { createSupabaseAdmin } from '../../../core/supabase'
import { databaseResult } from '../../../modules/core/database'

export default apiHandler('auth.bootstrap.status', async (event) => {
  const config = parseRuntimeConfig(useRuntimeConfig(event))
  const enabled = Boolean(config.supabaseSecretKey)
  if (!enabled) return { enabled: false, available: false }

  const { admin } = createSupabaseAdmin(event)
  const { data: systemRoles, error: roleLookupError } = await admin
    .from('roles')
    .select('id')
    .eq('system_role', true)
  if (
    roleLookupError &&
    ['42P01', '42703', 'PGRST204', 'PGRST205'].includes(
      roleLookupError.code,
    )
  )
    throw new ApiError('BOOTSTRAP_NOT_READY')
  if (roleLookupError) throw new ApiError('UNAVAILABLE')
  if (systemRoles.length !== 1) throw new ApiError('BOOTSTRAP_NOT_READY')

  const { data: departments, error: departmentLookupError } = await admin
    .from('departments')
    .select('id')
    .eq('name', 'Executive Management')
  if (
    departmentLookupError &&
    ['42P01', '42703', 'PGRST204', 'PGRST205'].includes(
      departmentLookupError.code,
    )
  )
    throw new ApiError('BOOTSTRAP_NOT_READY')
  if (departmentLookupError) throw new ApiError('UNAVAILABLE')
  if (departments.length !== 1) throw new ApiError('BOOTSTRAP_NOT_READY')

  const result = await admin.rpc('erp_admin_bootstrap_available')
  if (
    result.error?.code === '42P01' ||
    result.error?.code === '42883' ||
    result.error?.code === '42703' ||
    result.error?.code === 'PGRST202' ||
    result.error?.code === 'PGRST204' ||
    result.error?.code === 'PGRST205'
  )
    throw new ApiError('BOOTSTRAP_NOT_READY')
  return { enabled: true, available: databaseResult(result) }
})
