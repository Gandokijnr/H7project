import { getRouterParam } from 'h3'
import type {
  Invoice,
  Receipt,
} from '../../../../../../shared/contracts/finance'
import { entityIdSchema } from '../../../../../../shared/validation/common'
import { financeAccess } from '../../../../../../shared/validation/finance'
import { ApiError, apiHandler } from '../../../../../core/api'
import { requireUser } from '../../../../../core/auth'
import { validateInput } from '../../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../../modules/core/database'
import {
  renderFinancePdf,
  type FinanceDocument,
} from '../../../../../modules/finance/pdf'

export default apiHandler('finance.document', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!financeAccess.some((code) => context.permissions.includes(code)))
    throw new ApiError('FORBIDDEN')
  const kind = getRouterParam(event, 'kind')
  const id = validateInput(entityIdSchema, getRouterParam(event, 'id'))
  let data: FinanceDocument
  if (kind === 'invoice') {
    const result = await supabase
      .from('finance_invoices')
      .select('number,issued_on,due_on,status,amount::text,lines,snapshot')
      .eq('id', id)
      .maybeSingle()
    const invoice = databaseResult(result) as Invoice | null
    if (!invoice) throw new ApiError('NOT_FOUND')
    data = {
      title: invoice.status === 'void' ? 'Invoice (void)' : 'Invoice',
      number: invoice.number,
      metadata: [
        ['Customer', invoice.snapshot.customer],
        ['Email', invoice.snapshot.email ?? ''],
        ['Phone', invoice.snapshot.phone ?? ''],
        ['Project', invoice.snapshot.project],
        ['Unit', invoice.snapshot.unit],
        ['Issued', invoice.issued_on],
        ['Due', invoice.due_on],
      ],
      items: invoice.lines.map((line) => [
        line.description,
        'NGN ' + line.amount,
      ]),
      total: 'NGN ' + invoice.amount,
    }
  } else if (kind === 'receipt') {
    const result = await supabase
      .from('finance_receipts')
      .select('number,version,issuer_name,snapshot')
      .eq('id', id)
      .maybeSingle()
    const receipt = databaseResult(result) as Receipt | null
    if (!receipt) throw new ApiError('NOT_FOUND')
    const snapshot = receipt.snapshot
    data = {
      title:
        receipt.version === 1 ? 'Payment receipt' : 'Reissued payment receipt',
      number: receipt.number,
      metadata: [
        ['Customer', snapshot.customer],
        ['Email', snapshot.email ?? ''],
        ['Phone', snapshot.phone ?? ''],
        ['Project', snapshot.project],
        ['Unit', snapshot.unit],
        ['Payment date', snapshot.payment_date],
        ['Reference', snapshot.payment_reference],
        ['Authorized issuer', receipt.issuer_name],
      ],
      items: [['Verified payment', 'NGN ' + snapshot.amount]],
      total: 'NGN ' + snapshot.amount,
    }
  } else throw new ApiError('NOT_FOUND')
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
  const pdf = await renderFinancePdf(data, fonts)
  return {
    filename: data.number + '.pdf',
    content: btoa(
      Array.from(pdf, (byte) => String.fromCharCode(byte)).join(''),
    ),
  }
})
