import { getRouterParam } from 'h3'
import { entityIdSchema } from '../../../../../shared/validation/common'
import { ApiError, apiHandler } from '../../../../core/api'
import { requireUser } from '../../../../core/auth'
import { validateInput } from '../../../../core/validation'
import {
  databaseResult,
  getStaffContext,
} from '../../../../modules/core/database'
import { renderFinancePdf } from '../../../../modules/finance/pdf'

const labels = {
  planned: 'Planned activities',
  completed: 'Completed activities',
  summary: 'Progress summary',
  delays: 'Delays',
  risks: 'Risks and challenges',
  upcoming: 'Upcoming activities',
} as const
export default apiHandler('construction.report.pdf', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.permissions.includes('construction.view'))
    throw new ApiError('FORBIDDEN')
  const id = validateInput(entityIdSchema, getRouterParam(event, 'id'))
  const report = databaseResult(
    await supabase
      .from('construction_submissions')
      .select('title,period_start,period_end,details,review_notes,reviewed_at')
      .eq('id', id)
      .eq('kind', 'weekly')
      .eq('status', 'approved')
      .maybeSingle(),
  )
  if (!report) throw new ApiError('NOT_FOUND')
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
  const body = Object.entries(labels)
    .map(([field, label]) => label + '\n' + (report.details[field] || '—'))
    .join('\n\n')
  const number = 'WEEK-' + id.slice(0, 8).toUpperCase()
  const bytes = await renderFinancePdf(
    {
      title: report.title,
      number,
      metadata: [['Period', report.period_start + ' to ' + report.period_end]],
      items: [],
      total: '',
      body:
        body +
        (report.review_notes
          ? '\n\nManagement comments\n' + report.review_notes
          : ''),
      issuedAt: report.reviewed_at ?? undefined,
    },
    fonts,
  )
  return {
    filename: number + '.pdf',
    content: btoa(
      Array.from(bytes, (byte) => String.fromCharCode(byte)).join(''),
    ),
  }
})
