import { readBody } from 'h3'
import { reportingKpiInput } from '../../../../shared/validation/reporting'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('reporting.kpi.save', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (
    !['reporting.view', 'reporting.manage'].every((permission) =>
      context.globalPermissions.includes(permission),
    )
  ) {
    throw new ApiError('FORBIDDEN')
  }
  const payload = validateInput(reportingKpiInput, await readBody(event))
  return {
    id: databaseResult(await supabase.rpc('save_reporting_kpi', { payload })),
  }
})
