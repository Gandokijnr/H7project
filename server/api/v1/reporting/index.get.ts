import { getQuery, setResponseHeader } from 'h3'
import { reportQuery } from '../../../../shared/validation/reporting'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { getStaffContext } from '../../../modules/core/database'
import { loadManagementReport } from '../../../modules/reporting/database'
import { exportReport } from '../../../modules/reporting/export'

export default apiHandler('reporting.read', async (event) => {
  setResponseHeader(event, 'cache-control', 'private, no-store')
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const query = validateInput(reportQuery, getQuery(event))
  if (
    !context.globalPermissions.includes('reporting.view') ||
    (query.format && !context.globalPermissions.includes('reporting.export'))
  ) {
    throw new ApiError('FORBIDDEN')
  }
  const report = await loadManagementReport(supabase, query)
  if (!query.format) return report
  return exportReport(report, query.format, query.section)
})
