import type { SupabaseClient } from '@supabase/supabase-js'
import type {
  CoreResources,
  StaffContext,
} from '../../../shared/contracts/core'
import { ApiError } from '../../core/api'

export function databaseResult<T>(result: {
  data: T
  error: { code: string } | null
}): T {
  const code = result.error?.code
  if (!result.error) return result.data
  if (code === '42501') throw new ApiError('FORBIDDEN')
  if (code === 'P0002') throw new ApiError('NOT_FOUND')
  if (code === '23505' || code === '23514' || code === '23503')
    throw new ApiError('CONFLICT')
  if (code?.startsWith('22') || code === '23502')
    throw new ApiError('INVALID_INPUT')
  if (!code || code.startsWith('08') || code === '57014' || code === 'PGRST002')
    throw new ApiError('UNAVAILABLE')
  throw new ApiError('INTERNAL_ERROR')
}

export async function getStaffContext(
  supabase: SupabaseClient,
): Promise<StaffContext> {
  const context = databaseResult(await supabase.rpc('erp_context'))
  if (!context) throw new ApiError('FORBIDDEN')
  return context
}

const resources = {
  staff: {
    table: 'staff_profiles',
    columns: 'id,display_name,department_id,manager_id,active',
    order: 'display_name',
    permission: ['staff.view', 'staff.manage'],
  },
  departments: {
    table: 'departments',
    columns: 'id,name,head_id',
    order: 'name',
  },
  roles: {
    table: 'roles',
    columns: 'id,name,system_role',
    order: 'name',
    global: ['roles.view', 'roles.manage'],
  },
  permissions: {
    table: 'permissions',
    columns: 'code',
    order: 'code',
    global: ['roles.view', 'roles.manage'],
  },
  'role-permissions': {
    table: 'role_permissions',
    columns: 'role_id,permission_code',
    order: 'role_id',
    secondary: 'permission_code',
    global: ['roles.view', 'roles.manage'],
  },
  assignments: {
    table: 'role_assignments',
    columns: 'id,staff_id,role_id,scope,scope_id',
    order: 'id',
    global: ['roles.view', 'roles.manage'],
  },
  definitions: {
    table: 'workflow_definitions',
    columns: 'id,name,department_id',
    order: 'name',
    permission: ['workflows.view', 'workflows.create', 'workflows.manage'],
  },
  versions: {
    table: 'workflow_versions',
    columns: 'id,definition_id,version',
    order: 'version',
    permission: ['workflows.view', 'workflows.create', 'workflows.manage'],
  },
  steps: {
    table: 'workflow_steps',
    columns:
      'version_id,position,name,approver_id,parallel_approver_ids,deadline_hours',
    order: 'position',
    parent: 'version_id',
  },
  workflows: {
    table: 'workflow_instances',
    columns: '*',
    order: 'created_at',
    newest: true,
  },
  history: {
    table: 'workflow_history',
    columns: '*',
    order: 'revision',
    parent: 'instance_id',
  },
  tasks: { table: 'tasks', columns: '*', order: 'created_at', newest: true },
  comments: {
    table: 'task_comments',
    columns: '*',
    order: 'created_at',
    parent: 'task_id',
  },
  notifications: {
    table: 'notifications',
    columns: '*',
    order: 'created_at',
    newest: true,
  },
  audit: {
    table: 'audit_events',
    columns: '*',
    order: 'created_at',
    newest: true,
    global: ['audit.view'],
  },
  settings: {
    table: 'system_settings',
    columns: 'organization_name',
    order: 'id',
    global: ['settings.view', 'settings.manage'],
  },
} satisfies Record<
  Exclude<
    keyof CoreResources,
    'directory' | 'references' | 'approvals' | 'legal-review'
  >,
  {
    table: string
    columns: string
    order: string
    secondary?: string
    parent?: string
    newest?: boolean
    permission?: string[]
    global?: string[]
  }
>

export async function listResource(
  supabase: SupabaseClient,
  context: StaffContext,
  resource: string,
  parent: string | undefined,
  from: number,
  to: number,
) {
  if (resource === 'directory' || resource === 'references') {
    const procedure =
      resource === 'directory' ? 'erp_directory' : 'erp_references'
    return databaseResult(await supabase.rpc(procedure).range(from, to))
  }
  if (resource === 'approvals')
    return databaseResult(
      await supabase.rpc('erp_approval_inbox').range(from, to),
    )
  if (resource === 'legal-review') {
    if (!parent) throw new ApiError('INVALID_INPUT')
    return databaseResult(
      await supabase.rpc('erp_legal_review', { workflow_key: parent }),
    )
  }
  if (!Object.hasOwn(resources, resource)) throw new ApiError('NOT_FOUND')
  const config: (typeof resources)[keyof typeof resources] =
    resources[resource as keyof typeof resources]
  if (
    'global' in config &&
    !config.global.some((permission) =>
      context.globalPermissions.includes(permission),
    )
  )
    throw new ApiError('FORBIDDEN')
  if (
    'permission' in config &&
    !config.permission.some((permission) =>
      context.permissions.includes(permission),
    )
  )
    throw new ApiError('FORBIDDEN')
  let query = supabase.from(config.table).select(config.columns)
  if ('parent' in config) {
    if (!parent) throw new ApiError('INVALID_INPUT')
    query = query.eq(config.parent, parent)
  }
  query = query.order(config.order, {
    ascending: !('newest' in config && config.newest),
  })
  if ('secondary' in config) query = query.order(config.secondary)
  else if (!['permissions', 'settings', 'steps'].includes(resource))
    query = query.order('id')
  return databaseResult(await query.range(from, to))
}
