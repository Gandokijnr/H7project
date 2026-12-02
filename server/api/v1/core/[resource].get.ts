import { getQuery, getRouterParam } from 'h3'
import { z } from 'zod'
import {
  entityIdSchema,
  paginationSchema,
} from '../../../../shared/validation/common'
import { apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { getStaffContext, listResource } from '../../../modules/core/database'

const querySchema = paginationSchema.extend({
  parent: entityIdSchema.optional(),
  page: z.coerce.number().int().min(1).max(100000).default(1),
})

export default apiHandler('core.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  const { parent, page, pageSize } = validateInput(querySchema, getQuery(event))
  const offset = (page - 1) * pageSize
  return listResource(
    supabase,
    context,
    getRouterParam(event, 'resource') ?? '',
    parent,
    offset,
    offset + pageSize - 1,
  )
})
