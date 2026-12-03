import { getQuery } from 'h3'
import { portalUpload } from '../../../../shared/validation/portal'
import { ApiError, apiHandler } from '../../../core/api'
import { createSupabaseAdmin } from '../../../core/supabase'
import { validateInput } from '../../../core/validation'
import { databaseResult } from '../../../modules/core/database'
import { requireCustomer } from '../../../modules/portal/access'
import { readPortalFile } from '../../../modules/portal/files'

export default apiHandler('portal.upload', async (event) => {
  const db = await requireCustomer(event)
  const query = validateInput(portalUpload, getQuery(event))
  const file = await readPortalFile(event)
  const { admin } = createSupabaseAdmin(event)
  const prepared = databaseResult(
    await db.rpc('portal_command', {
      action_name: 'upload.prepare',
      data: { ...query, mime: file.type },
    }),
  )
  const bucket = admin.storage.from('erp-private')
  const uploaded = await bucket.upload(prepared.path, file.bytes, {
    contentType: file.type,
    cacheControl: '0',
    upsert: false,
  })
  if (uploaded.error) throw new ApiError('UNAVAILABLE')
  try {
    return databaseResult(
      await db.rpc('portal_command', {
        action_name: 'upload.submit',
        data: { id: prepared.id },
      }),
    )
  } catch (error) {
    if (
      error instanceof ApiError &&
      ['NOT_FOUND', 'INVALID_INPUT', 'FORBIDDEN', 'CONFLICT'].includes(
        error.code,
      )
    )
      await bucket.remove([prepared.path])
    throw error
  }
})
