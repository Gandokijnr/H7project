import { getRouterParam } from 'h3'
import { entityIdSchema } from '../../../../../shared/validation/common'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { validateInput } from '../../../../core/validation'
export default apiHandler('portal.attachment', async (event) => {
  const { supabase } = await requireUser(event)
  const id = validateInput(entityIdSchema, getRouterParam(event, 'id'))
  const file = await supabase.storage
    .from('erp-private')
    .createSignedUrl('portal/' + id, 60, { download: true })
  if (file.error || !file.data) throw new ApiError('NOT_FOUND')
  return { url: file.data.signedUrl }
})
