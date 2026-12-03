import { portalStaff } from '../../../../shared/validation/portal'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { createSupabaseAdmin } from '../../../core/supabase'
import { readInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'
import { approvedSigningUrl } from '../../../modules/portal/access'
export default apiHandler('portal.staff.command', async (event) => {
  const { supabase, user } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const data = await readInput(event, portalStaff)
  if (
    data.action !== 'review' &&
    !context.globalPermissions.includes('portal.manage')
  )
    throw new ApiError('FORBIDDEN')
  if (data.action === 'invite') {
    const { admin, origin } = createSupabaseAdmin(event)
    const address = databaseResult(
      await supabase.rpc('portal_invitation', { customer_key: data.id }),
    )
    const response = await admin.auth.admin.inviteUserByEmail(address, {
      redirectTo: new URL('/portal/password', origin).href,
    })
    if (response.error || !response.data.user) {
      if (response.error?.status === 429)
        throw new ApiError('INVITATION_RATE_LIMITED')
      if (response.error?.code === 'email_address_not_authorized')
        throw new ApiError('INVITATION_SMTP_REQUIRED')
      throw new ApiError('INVITATION_DELIVERY_FAILED')
    }
    databaseResult(
      await admin.rpc('portal_bind', {
        customer_key: data.id,
        account_key: response.data.user.id,
      }),
    )
    return { sent: true }
  }
  if (data.action === 'signing') {
    const { admin } = createSupabaseAdmin(event)
    const digest = databaseResult(
      await admin.rpc('portal_signing_set', {
        record_key: data.id,
        actor: user.id,
        link: approvedSigningUrl(data.url),
        deadline: data.expiry,
      }),
    )
    return { digest }
  }
  return databaseResult(
    await supabase.rpc('portal_staff', { action_name: data.action, data }),
  )
})
