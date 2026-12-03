import { z } from 'zod'
import { entityIdSchema } from './common'

const id = entityIdSchema
const optionalId = id.nullish()
const name = z.string().trim().min(1).max(120)
const title = z.string().trim().min(1).max(160)
const revision = z.number().int().min(0).max(2147483646)
const transition = z.object({ id, revision })
export const priorities = ['low', 'normal', 'high', 'urgent'] as const
export const taskStates = [
  'open',
  'in_progress',
  'completed',
  'archived',
] as const
export const scopes = ['global', 'department', 'assigned', 'project'] as const
const taskDetails = z.object({
  title,
  assigneeId: id,
  priority: z.enum(priorities),
  dueOn: z.iso.date().nullish(),
})
export const invitationSchema = z.object({
  email: z.email().max(254),
  displayName: name,
  departmentId: optionalId,
})
export const adminBootstrapSchema = z.object({
  email: z.email().max(254),
  displayName: name,
  password: z.string().min(12).max(128),
  setupCode: z.string().min(32).max(256),
})
export const commandSchemas = {
  'profile.edit': z.object({ displayName: name }),
  'staff.edit': z.object({
    id,
    displayName: name,
    departmentId: optionalId,
    managerId: optionalId,
    active: z.boolean(),
  }),
  'department.save': z.object({ id: optionalId, name, headId: optionalId }),
  'role.save': z.object({
    id: optionalId,
    name,
    permissions: z.array(z.string().regex(/^[a-z][a-z_]*\.[a-z]+$/)).max(100),
  }),
  'role.assign': z
    .object({
      roleId: id,
      staffId: id,
      scope: z.enum(scopes),
      scopeId: optionalId,
    })
    .refine(
      ({ scope, scopeId }) =>
        Boolean(scopeId) === (scope === 'department' || scope === 'project'),
    ),
  'role.revoke': z.object({ id }),
  'settings.edit': z.object({ organizationName: name }),
  'reference.create': z.object({
    recordType: z.string().regex(/^[a-z][a-z0-9_]{0,63}$/),
    recordId: id,
    departmentId: optionalId,
    projectId: optionalId,
  }),
  'workflow.publish': z.object({
    definitionId: optionalId,
    name,
    departmentId: optionalId,
    steps: z
      .array(z.object({ name, approverId: id }))
      .min(1)
      .max(20),
  }),
  'workflow.create': z.object({
    versionId: id,
    title,
    referenceId: optionalId,
  }),
  'workflow.edit': transition.extend({ title }),
  'workflow.submit': transition,
  'workflow.start': transition,
  'workflow.approve': transition,
  'workflow.reject': transition,
  'workflow.return': transition,
  'workflow.complete': transition,
  'task.create': taskDetails.extend({
    referenceId: optionalId,
    workflowId: optionalId,
  }),
  'task.edit': taskDetails.extend({ id }),
  'task.status': z.object({
    id,
    status: z.enum(['open', 'in_progress', 'completed']),
  }),
  'task.comment': z.object({ id, body: z.string().trim().min(1).max(4000) }),
  'task.archive': z.object({ id }),
  'notification.read': z.object({ id }),
}
export type CommandName = keyof typeof commandSchemas
export function isCommand(value: string): value is CommandName {
  return Object.hasOwn(commandSchemas, value)
}
