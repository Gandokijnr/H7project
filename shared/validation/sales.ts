import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'

export const sources = [
  'website',
  'meta_ads',
  'whatsapp',
  'calls',
  'walk_ins',
  'referrals',
  'events',
] as const
export const stages = [
  'lead_generated',
  'contacted',
  'inspection_booked',
  'inspection_conducted',
  'qualified',
  'not_qualified',
  'offer_letter',
  'payment',
] as const
export const activityKinds = [
  'call',
  'whatsapp',
  'email',
  'meeting',
  'inspection',
  'follow_up',
] as const
export const salesAccess = ['sales.view', 'sales.manage']
const note = z.string().trim().min(1).max(4000)
const money = z
  .string()
  .regex(/^\d{1,14}(\.\d{1,2})?$/)
  .nullish()
const time = z.iso.datetime({ offset: true })
const optionalId = id.nullish()
const leadFields = {
  fullName: z.string().trim().min(1).max(160),
  phone: z
    .string()
    .trim()
    .max(40)
    .refine((value) => {
      const digits = value.replace(/\D/g, '')
      return digits.length >= 8 && digits.length <= 15
    })
    .nullish(),
  email: z.email().max(254).nullish(),
  source: z.enum(sources),
  projectId: optionalId,
  propertyTypeId: optionalId,
  unitId: optionalId,
  budget: money,
  estimatedValue: money,
  followUpAt: time.nullish(),
  notes: z.string().trim().max(4000).nullish(),
}
const requireContact = (data: {
  phone?: string | null
  email?: string | null
}) => !!(data.phone || data.email)
export const salesCommands = {
  'lead.create': z.object(leadFields).refine(requireContact),
  'lead.edit': z.object({ id, ...leadFields }).refine(requireContact),
  'lead.assign': z.object({ id, representativeId: optionalId }),
  'lead.activity': z.object({ id, kind: z.enum(activityKinds), body: note }),
  'lead.stage': z.object({
    id,
    stage: z.enum([
      'lead_generated',
      'contacted',
      'inspection_conducted',
      'offer_letter',
    ]),
    reason: note.nullish(),
  }),
  'lead.qualify': z.object({
    id,
    stage: z.enum(['qualified', 'not_qualified']),
    criterionIds: z.array(id).max(100),
    reason: note.nullish(),
  }),
  'lead.merge': z.object({ id, sourceId: id, reason: note }),
  'lead.offer': z
    .object({
      id,
      unitId: id,
      quotedPrice: money,
      quotedTerms: z.string().trim().min(1).max(2000).nullish(),
    })
    .refine((row) => Boolean(row.quotedPrice) === Boolean(row.quotedTerms)),
  'lead.convert': z.object({ id }),
  'customer.link': z.object({ id, unitId: id }),
  'inspection.book': z.object({ id, scheduledAt: time }),
  'inspection.reschedule': z.object({ id, scheduledAt: time }),
  'inspection.cancel': z.object({ id, reason: note }),
  'inspection.finish': z.object({
    id,
    attended: z.boolean(),
    outcome: note,
    followUpNotes: note.nullish(),
  }),
  'criteria.save': z.object({
    id: optionalId,
    name: z.string().trim().min(1).max(120),
    points: z.number().int().min(1).max(100),
    active: z.boolean(),
  }),
  'settings.save': z.object({
    threshold: z.number().int().min(1).max(10000),
    versionId: optionalId,
  }),
  'forecast.save': z.object({
    stage: z.enum(stages),
    probability: z.number().int().min(0).max(100),
  }),
}
export type SalesAction = keyof typeof salesCommands
export function isSalesAction(action: string): action is SalesAction {
  return Object.hasOwn(salesCommands, action)
}
export const salesQuery = paginationSchema.extend({
  page: z.coerce.number().int().min(1).max(100000).default(1),
  id: id.optional(),
  parent: id.optional(),
  stage: z.enum(stages).optional(),
  source: z.enum(sources).optional(),
  upcoming: z.enum(['1']).optional(),
})
export const salesImport = z.object({ csv: z.string().min(1).max(250000) })
