import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'
import { fileMimeTypes } from './inventory'

export const constructionFileTypes = [
  'architecture',
  'structure',
  'engineering',
  'site_photo',
  'construction_report',
  'revised_drawing',
] as const
export const constructionFileLimit = 50 * 1024 * 1024
const optionalId = id.nullish()
const label = z.string().trim().min(1).max(160)
const date = z.iso.date()
const long = z.string().trim().max(8000)
const requiredLong = long.min(1)
const project = z.object({ projectId: id })
const target = project.extend({ id })
const positiveWeight = z
  .string()
  .regex(/^\d{1,8}(\.\d{1,2})?$/)
  .refine((v) => Number(v) > 0)
const percent = z
  .string()
  .regex(/^\d{1,3}(\.\d{1,2})?$/)
  .refine((v) => Number(v) <= 100)
const submission = project.extend({
  title: label,
  periodStart: date,
  periodEnd: date,
  fileId: optionalId,
})
export const constructionQuery = paginationSchema.extend({ project: id })
export const constructionCommands = {
  'file.prepare': project.extend({
    unitId: optionalId,
    previousId: optionalId,
    name: z.string().trim().min(1).max(180),
    classification: z.enum(constructionFileTypes),
    mimeType: z.enum(fileMimeTypes),
    size: z.number().int().min(1).max(constructionFileLimit),
  }),
  'file.finalize': target,
  'plan.setup': project.extend({ versionId: optionalId }),
  'stage.save': project.extend({
    id: optionalId,
    name: z.string().trim().min(1).max(120),
    position: z.number().int().min(1).max(100),
  }),
  'milestone.save': project.extend({
    id: optionalId,
    stageId: id,
    name: label,
    building: z.string().trim().max(120).nullish(),
    unitId: optionalId,
    ownerId: id,
    plannedStart: date,
    plannedFinish: date,
    dependencyId: optionalId,
    overlapApproved: z.boolean(),
    weight: positiveWeight,
  }),
  'defect.create': project.extend({
    unitId: optionalId,
    category: z.string().trim().min(1).max(120),
    description: requiredLong,
    severity: z.enum(['minor', 'major', 'critical']),
    ownerId: id,
    dueOn: date,
    fileId: optionalId,
  }),
  'submission.create': z.discriminatedUnion('kind', [
    submission.extend({
      kind: z.literal('progress'),
      milestoneId: id,
      details: z.object({
        percent,
        actualStart: date.nullish(),
        actualFinish: date.nullish(),
      }),
    }),
    submission.extend({
      kind: z.literal('daily'),
      stageId: id,
      details: z.object({
        completed: requiredLong,
        inProgress: long,
        observations: long,
        challenges: long,
      }),
    }),
    submission.extend({
      kind: z.literal('weekly'),
      stageId: optionalId,
      details: z.object({
        planned: long,
        completed: long,
        summary: requiredLong,
        delays: long,
        risks: long,
        upcoming: long,
      }),
    }),
    submission.extend({
      kind: z.literal('repair'),
      defectId: id,
      details: z.object({ evidence: requiredLong }),
    }),
    submission.extend({
      kind: z.literal('update'),
      stageId: optionalId,
      details: z.object({ message: requiredLong }),
    }),
  ]),
  'submission.submit': target,
  'submission.finalize': target.extend({
    comment: z.string().trim().max(4000).nullish(),
  }),
  'handover.policy': project.extend({
    versionId: id,
    minimumPaidPercent: percent,
    checklist: z.array(z.string().trim().min(1).max(180)).min(1).max(30),
    requiredDocumentKinds: z
      .array(
        z.enum([
          'offer_letter',
          'application_form',
          'allocation_letter',
          'payment_acknowledgment',
          'legal_agreement',
          'other',
        ]),
      )
      .max(6),
  }),
  'handover.submit': target.extend({
    allocationId: id,
    checked: z.array(z.string().trim().min(1).max(180)).min(1).max(30),
  }),
  'handover.complete': target.extend({ allocationId: id, fileId: id }),
}
export type ConstructionAction = keyof typeof constructionCommands
