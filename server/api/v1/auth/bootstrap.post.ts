import { adminBootstrapSchema } from '../../../../shared/validation/core'
import { ApiError, apiHandler } from '../../../core/api'
import { parseRuntimeConfig } from '../../../core/config'
import { createSupabaseAdmin } from '../../../core/supabase'
import { readInput } from '../../../core/validation'
import { databaseResult } from '../../../modules/core/database'

async function matchesSetupCode(expected: string, supplied: string) {
  const encoder = new TextEncoder()
  const [expectedDigest, suppliedDigest] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    crypto.subtle.digest('SHA-256', encoder.encode(supplied)),
  ])
  const expectedBytes = new Uint8Array(expectedDigest)
  const suppliedBytes = new Uint8Array(suppliedDigest)
  let mismatch = expected.length ^ supplied.length
  for (let index = 0; index < expectedBytes.length; index += 1)
    mismatch |= (expectedBytes[index] ?? 0) ^ (suppliedBytes[index] ?? 0)
  return mismatch === 0
}

export default apiHandler('auth.bootstrap', async (event) => {
  const input = await readInput(event, adminBootstrapSchema)
  const config = parseRuntimeConfig(useRuntimeConfig(event))
  if (!config.adminSetupCode || !config.adminSetupEmail)
    throw new ApiError('UNAVAILABLE')
  if (
    !(await matchesSetupCode(config.adminSetupCode, input.setupCode)) ||
    input.email.toLowerCase() !== config.adminSetupEmail.toLowerCase()
  ) {
    throw new ApiError('FORBIDDEN')
  }

  const { admin } = createSupabaseAdmin(event)
  const { data: systemRoles, error: roleLookupError } = await admin
    .from('roles')
    .select('id')
    .eq('system_role', true)
  if (roleLookupError) {
    if (
      roleLookupError.code === '42P01' ||
      roleLookupError.code === '42703' ||
      roleLookupError.code === 'PGRST205'
    ) {
      throw new ApiError('BOOTSTRAP_NOT_READY')
    }
    throw new ApiError('UNAVAILABLE')
  }
  if (systemRoles.length !== 1) throw new ApiError('BOOTSTRAP_NOT_READY')

  if (!databaseResult(await admin.rpc('erp_admin_bootstrap_available')))
    throw new ApiError('CONFLICT')

  const email = input.email.toLowerCase()
  const { data, error } = await admin.auth.admin.createUser({
    email,
    password: input.password,
    email_confirm: true,
  })
  if (error) {
    if (error.code === 'email_exists' || error.code === 'user_already_exists')
      throw new ApiError('AUTH_ACCOUNT_EXISTS')
    throw new ApiError('UNAVAILABLE')
  }
  if (!data.user) throw new ApiError('UNAVAILABLE')

  const bootstrap = await admin.rpc('erp_bootstrap_administrator', {
    email_address: email,
    staff_name: input.displayName,
  })
  if (bootstrap.error) {
    const { error: cleanupError } = await admin.auth.admin.deleteUser(
      data.user.id,
    )
    if (cleanupError) throw new ApiError('BOOTSTRAP_CLEANUP_FAILED')
    if (
      bootstrap.error.code === '23503' ||
      bootstrap.error.code === '42P01' ||
      bootstrap.error.code === '42883'
    ) {
      throw new ApiError('BOOTSTRAP_NOT_READY')
    }
    databaseResult(bootstrap)
  }
  return { registered: true }
})
