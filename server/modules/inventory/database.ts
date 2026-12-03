import type { SupabaseClient } from '@supabase/supabase-js'
import type { z } from 'zod'
import type { StaffContext } from '../../../shared/contracts/core'
import {
  inventoryAccess,
  type inventoryQuery,
  projectStatuses,
  typeAccess,
  unitStatuses,
} from '../../../shared/validation/inventory'
import { ApiError } from '../../core/api'
import { databaseResult } from '../core/database'

type Query = z.output<typeof inventoryQuery>

export async function listInventory(
  supabase: SupabaseClient,
  context: StaffContext,
  resource: string,
  filters: Query,
) {
  const { project, unit, type, status, reference, page, pageSize } = filters
  const start = (page - 1) * pageSize
  const end = start + pageSize - 1
  const canReadUnits = ['inventory.view', 'inventory.manage'].some((code) =>
    context.permissions.includes(code),
  )
  const canReadProjects = inventoryAccess.some((code) =>
    context.permissions.includes(code),
  )
  const canReadTypes =
    canReadUnits ||
    typeAccess.some((code) => context.permissions.includes(code))
  if (resource === 'types') {
    if (!canReadTypes) throw new ApiError('FORBIDDEN')
    return databaseResult(
      await supabase
        .from('property_types')
        .select('*')
        .order('name')
        .order('id')
        .range(start, end),
    )
  }
  if (!canReadProjects) throw new ApiError('FORBIDDEN')
  if (resource === 'projects') {
    let query = supabase.from('projects').select('*')
    if (project) query = query.eq('id', project)
    if (status && projectStatuses.some((value) => value === status))
      query = query.eq('status', status)
    return databaseResult(
      await query.order('name').order('id').range(start, end),
    )
  }
  if (resource === 'availability') {
    if (!canReadUnits) throw new ApiError('FORBIDDEN')
    let query = supabase.from('project_availability').select('*')
    if (project) query = query.eq('project_id', project)
    return databaseResult(await query.order('project_id').range(start, end))
  }
  if (!project) throw new ApiError('INVALID_INPUT')
  if (resource === 'files') {
    let query = supabase
      .from('project_files')
      .select('id,project_id,unit_id,name,kind,mime_type')
      .eq('project_id', project)
      .eq('storage_scope', 'inventory')
    query = unit ? query.eq('unit_id', unit) : query.is('unit_id', null)
    return databaseResult(
      await query
        .order('created_at', { ascending: false })
        .order('id')
        .range(start, end),
    )
  }
  if (resource === 'activity') {
    return databaseResult(
      await supabase
        .rpc('inventory_activity', {
          project_key: project,
          unit_key: unit ?? null,
        })
        .range(start, end),
    )
  }
  if (!canReadUnits) throw new ApiError('FORBIDDEN')
  if (resource === 'units') {
    let query = supabase
      .from('property_units')
      .select(
        'id,project_id,reference,unit_number,property_type_id,building,floor,area_sqm::text,bedrooms,asking_price::text,status,notes',
      )
      .eq('project_id', project)
    if (unit) query = query.eq('id', unit)
    if (reference) query = query.ilike('reference', reference + '%')
    if (type) query = query.eq('property_type_id', type)
    if (status && unitStatuses.some((value) => value === status))
      query = query.eq('status', status)
    return databaseResult(await query.order('reference').range(start, end))
  }
  if (resource === 'reservations' && unit) {
    const rows = databaseResult(
      await supabase
        .from('property_units')
        .select('id')
        .eq('project_id', project)
        .eq('id', unit),
    )
    if (!rows?.length) throw new ApiError('NOT_FOUND')
    return databaseResult(
      await supabase
        .from('unit_reservations')
        .select('id,unit_id,status,expires_at')
        .eq('unit_id', unit)
        .order('created_at', { ascending: false })
        .order('id')
        .range(start, end),
    )
  }
  throw new ApiError('NOT_FOUND')
}
