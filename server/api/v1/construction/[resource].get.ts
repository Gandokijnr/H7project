import { getQuery, getRouterParam } from 'h3'
import { constructionQuery } from '../../../../shared/validation/construction'
import { ApiError, apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { databaseResult, getStaffContext } from '../../../modules/core/database'

const resources = {
  plan: ['construction_plans', 'project_id'],
  stages: ['construction_stages', 'position'],
  milestones: ['construction_milestones', 'id'],
  defects: ['construction_defects', 'created_at'],
  submissions: ['construction_submissions', 'created_at'],
  files: ['project_files', 'created_at'],
  policy: ['construction_handover_policies', 'project_id'],
} as const
export default apiHandler('construction.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  if (!context.permissions.includes('construction.view'))
    throw new ApiError('FORBIDDEN')
  const { project, page, pageSize } = validateInput(
    constructionQuery,
    getQuery(event),
  )
  if (
    !databaseResult(
      await supabase.rpc('construction_access', { project_key: project }),
    )
  )
    throw new ApiError('FORBIDDEN')
  const name = getRouterParam(event, 'resource') ?? ''
  if (name === 'summary')
    return databaseResult(
      await supabase.rpc('construction_summary', { project_key: project }),
    )
  const from = (page - 1) * pageSize
  if (name === 'handovers')
    return databaseResult(
      await supabase
        .rpc('construction_handovers', { project_key: project })
        .range(from, from + pageSize - 1),
    )
  if (!Object.hasOwn(resources, name)) throw new ApiError('NOT_FOUND')
  const [table, order] = resources[name as keyof typeof resources]
  return databaseResult(
    await supabase
      .from(table)
      .select('*')
      .eq('project_id', project)
      .order(order, { ascending: order !== 'created_at' })
      .range(from, from + pageSize - 1),
  )
})
