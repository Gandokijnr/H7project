import { getQuery, getRouterParam } from 'h3'
import { inventoryQuery } from '../../../../shared/validation/inventory'
import { apiHandler } from '../../../core/api'
import { requireUser } from '../../../core/auth'
import { validateInput } from '../../../core/validation'
import { getStaffContext } from '../../../modules/core/database'
import { listInventory } from '../../../modules/inventory/database'

export default apiHandler('inventory.list', async (event) => {
  const { supabase } = await requireUser(event)
  const context = await getStaffContext(supabase)
  return listInventory(
    supabase,
    context,
    getRouterParam(event, 'resource') ?? '',
    validateInput(inventoryQuery, getQuery(event)),
  )
})
