import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

export default apiHandler('reporting.options', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.globalPermissions.includes('reporting.view'))
    throw new ApiError('FORBIDDEN')
  const [projects, types] = await Promise.all([
    supabase.from('projects').select('id,name').order('name').order('id'),
    supabase.from('property_types').select('id,name').order('name').order('id'),
  ])
  return {
    projects: databaseResult(projects) ?? [],
    types: databaseResult(types) ?? [],
  }
})
