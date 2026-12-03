import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'
import { priorities } from './core'

const optionalId = id.nullish()
const time = z.iso.datetime({ offset: true })
const label = z.string().trim().min(1).max(120)
const body = z.string().trim().min(1).max(8000)
const revision = z.object({
  id,
  revision: z.number().int().min(0).max(2147483646),
})
const deadlines = { responseDueAt: time.nullish(), resolutionDueAt: time }
export const relationsQuery = paginationSchema.extend({ parent: id.optional() })
export const relationsCommands = {
  'category.create': z.object({ name: label }),
  'questionnaire.create': z.object({
    name: label,
    ratingPrompt: z.string().trim().min(1).max(500),
    feedbackPrompt: z.string().trim().min(1).max(500),
  }),
  'rule.create': z.object({
    priority: z.enum(priorities).nullish(),
    categoryId: optionalId,
    departmentId: optionalId,
    deadline: z.enum(['response', 'resolution']),
    staffId: id,
    versionId: optionalId,
  }),
  'rule.disable': z.object({ id }),
  'officer.assign': z.object({ customerId: id, staffId: id }),
  'communication.record': z.object({
    customerId: id,
    categoryId: optionalId,
    channel: z.enum(['call', 'email', 'whatsapp', 'meeting', 'visit', 'note']),
    visibility: z.enum(['internal', 'customer']),
    body,
    occurredAt: time,
    documentId: optionalId,
  }),
  'ticket.create': z.object({
    customerId: id,
    projectId: optionalId,
    unitId: optionalId,
    departmentId: optionalId,
    kind: z.enum(['complaint', 'request']),
    categoryId: id,
    priority: z.enum(priorities),
    description: body,
    ...deadlines,
  }),
  'ticket.assign': revision.extend({ staffId: id, departmentId: id }),
  'ticket.status': revision.extend({
    status: z.enum(['open', 'in_progress', 'resolved', 'closed']),
    notes: body.nullish(),
    responseDueAt: time.nullish(),
    resolutionDueAt: time.nullish(),
  }),
  'ticket.escalate': revision.extend({ ruleId: id }),
  'ticket.attach': revision.extend({ documentId: id }),
  'survey.record': z
    .object({
      customerId: id,
      questionnaireId: id,
      ticketId: optionalId,
      communicationId: optionalId,
      purchaseId: optionalId,
      rating: z.number().int().min(1).max(5),
      feedback: z.string().trim().max(8000).nullish(),
    })
    .refine(
      (data) =>
        [data.ticketId, data.communicationId, data.purchaseId].filter(Boolean)
          .length === 1,
    ),
}
export type RelationsAction = keyof typeof relationsCommands
export const relationsManagers = new Set<RelationsAction>([
  'ticket.assign',
  'ticket.escalate',
  'officer.assign',
  'category.create',
  'questionnaire.create',
  'rule.create',
  'rule.disable',
])
