import { getRouterParam } from 'h3'
import { z } from 'zod'
import { entityIdSchema } from '../../../../../../shared/validation/common'
import { ApiError, apiHandler } from '../../../../../core/api'
import { createSupabaseAdmin } from '../../../../../core/supabase'
import { validateInput } from '../../../../../core/validation'
import { databaseResult } from '../../../../../modules/core/database'
import { renderFinancePdf } from '../../../../../modules/finance/pdf'
import { requireCustomer } from '../../../../../modules/portal/access'

export default apiHandler('portal.document', async (event) => {
  const db = await requireCustomer(event)
  const kind = validateInput(
    z.enum(['document', 'invoice', 'receipt', 'handover']),
    getRouterParam(event, 'kind'),
  )
  const id = validateInput(entityIdSchema, getRouterParam(event, 'id'))
  if (kind === 'handover') {
    const file = databaseResult(
      await db.rpc('portal_handover_file', { record_key: id }),
    )
    if (!file || !['erp-private', 'erp-construction'].includes(file.bucket))
      throw new ApiError('NOT_FOUND')
    const link = await createSupabaseAdmin(event)
      .admin.storage.from(file.bucket)
      .createSignedUrl(file.path, 60, { download: true })
    if (link.error) throw new ApiError('NOT_FOUND')
    return { url: link.data.signedUrl }
  }
  const data = databaseResult(
    await db.rpc('portal_document', { kind_key: kind, record_key: id }),
  )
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
  const title =
    kind === 'document'
      ? data.title
      : kind === 'invoice'
        ? 'Invoice'
        : data.version === 1
          ? 'Payment receipt'
          : 'Reissued payment receipt'
  const metadata: [string, string][] =
    kind === 'document' ? [] : [['Issued', data.date ?? '']]
  if (data.snapshot)
    metadata.push(
      ['Customer', data.snapshot.customer ?? ''],
      ['Project', data.snapshot.project ?? ''],
      ['Unit', data.snapshot.unit ?? ''],
    )
  if (data.due) metadata.push(['Due', data.due])
  if (data.reference) metadata.push(['Reference', data.reference])
  if (data.issuer) metadata.push(['Authorized issuer', data.issuer])
  const items: [string, string][] =
    kind === 'invoice'
      ? data.lines.map((line: { description: string; amount: string }) => [
          line.description,
          'NGN ' + line.amount,
        ])
      : kind === 'receipt'
        ? [['Verified payment', 'NGN ' + data.amount]]
        : []
  const bytes = await renderFinancePdf(
    {
      title,
      number: data.number,
      metadata,
      items,
      total: data.amount ? 'NGN ' + data.amount : '',
      body: data.body,
      issuedAt: data.issuedAt,
    },
    fonts,
  )
  return {
    filename: data.number.replace(/[^A-Za-z0-9_.-]/g, '_') + '.pdf',
    content: Buffer.from(bytes).toString('base64'),
  }
})
