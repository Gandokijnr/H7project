import { invitationSchema } from '../../../../shared/validation/core'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { createSupabaseAdmin } from '../../../core/supabase'
import { readInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('auth.invite', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.globalPermissions.includes('staff.manage'))
    throw new ApiError('FORBIDDEN')
  const invitation = await readInput(event, invitationSchema)
  const { admin, origin } = createSupabaseAdmin(event)
  databaseResult(
    await supabase.rpc('erp_reserve_invitation', {
      email_address: invitation.email.toLowerCase(),
      staff_name: invitation.displayName,
      department: invitation.departmentId ?? null,
    }),
  )
  const { error } = await admin.auth.admin.inviteUserByEmail(invitation.email, {
    redirectTo: new URL('/auth/password', origin).href,
  })
  if (error) {
    if (error.code === 'email_exists' || error.code === 'user_already_exists')
      throw new ApiError('CONFLICT')
    if (error.code === 'email_address_not_authorized')
      throw new ApiError('INVITATION_SMTP_REQUIRED')
    if (error.status === 429 || error.code === 'over_email_send_rate_limit')
      throw new ApiError('INVITATION_RATE_LIMITED')
    if (error.code === 'email_address_invalid')
      throw new ApiError('INVALID_INPUT')
    throw new ApiError('INVITATION_DELIVERY_FAILED')
  }
  databaseResult(
    await supabase.rpc('erp_confirm_invitation', {
      email_address: invitation.email,
    }),
  )
  return { sent: true }
})
