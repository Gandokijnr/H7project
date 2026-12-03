import { getRouterParam } from 'h3'
import { entityIdSchema } from '../../../../../shared/validation/common'
import { adminAccess } from '../../../../../shared/validation/administration'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { validateInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'
import { renderFinancePdf } from '../../../../modules/finance/pdf'

export default apiHandler('administration.document', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!adminAccess.some((code) => context.permissions.includes(code)))
    throw new ApiError('FORBIDDEN')
  const id = validateInput(entityIdSchema, getRouterParam(event, 'id'))
  const row = databaseResult(
    await supabase
      .from('admin_documents')
      .select('title,reference,body,status,issued_at')
      .eq('id', id)
      .in('status', ['issued', 'archived'])
      .maybeSingle(),
  )
  if (!row?.issued_at) throw new ApiError('NOT_FOUND')
  const assets = useStorage('assets:finance-fonts')
  const fonts = await Promise.all(
    ['latin', 'latin-ext'].map(async (subset) => {
      const bytes = await assets.getItemRaw<Uint8Array>(
        'noto-sans-' + subset + '-400-normal.woff',
      )
      if (!bytes) throw new ApiError('UNAVAILABLE')
      return bytes
    }),
  )
  const pdf = await renderFinancePdf(
    {
      title: row.title,
      number: row.reference,
      metadata: [],
      items: [],
      total: '',
      body: row.body,
      issuedAt: row.issued_at,
    },
    fonts,
  )
  return {
    filename: row.reference.replaceAll('/', '-') + '.pdf',
    content: btoa(
      Array.from(pdf, (byte) => String.fromCharCode(byte)).join(''),
    ),
  }
})
