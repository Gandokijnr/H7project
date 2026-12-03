import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'
import { fileMimeTypes } from './inventory'
const optionalId = id.nullish()
const employee = z.object({ employeeId: id })
const target = z.object({ id })
const name = z.string().trim().min(1).max(160)
const label = z.string().trim().min(1).max(120)
const note = z.string().trim().min(1).max(8000)
const date = z.iso.date()
export const hrQuery = paginationSchema.extend({
  employee: id.optional(),
  parent: id.optional(),
})
export const hrCommands = {
  'development.template': z.object({
    name,
    kind: z.enum(['probation', 'performance', 'kpi', 'training']),
    instructions: note,
    versionId: id,
  }),
  'development.assign': z.object({
    employeeId: optionalId,
    departmentId: optionalId,
    templateId: id,
    reviewerId: id,
    startsOn: date,
    endsOn: date,
    reviewOn: date,
    targetValue: z
      .string()
      .regex(/^-?\d{1,12}(\.\d{1,4})?$/)
      .nullish(),
    measureUnit: z.string().trim().max(60).nullish(),
  }),
  'development.feedback': target.extend({ feedback: note }),
  'development.submit': target.extend({
    assessment: note,
    outcome: label,
    actualValue: z
      .string()
      .regex(/^-?\d{1,12}(\.\d{1,4})?$/)
      .nullish(),
    attendedOn: date.nullish(),
    expiresOn: date.nullish(),
    certificate: z.string().trim().max(180).nullish(),
  }),
  'development.finalize': target,
  'attendance.method': z.object({
    name: label,
    policyReference: z.string().trim().min(1).max(180),
  }),
  'attendance.record': employee.extend({
    methodId: id,
    attendedOn: date,
    status: z.enum(['present', 'absent', 'excused']),
  }),
  'settings.save': z.object({
    leaveWorkflow: optionalId,
    disciplineWorkflow: optionalId,
    exitWorkflow: optionalId,
    policyWorkflow: optionalId,
  }),
  'employee.save': z.object({
    id: optionalId,
    reference: z.string().trim().min(1).max(40),
    fullName: name,
    staffId: optionalId,
    departmentId: id,
    managerId: optionalId,
    designation: name,
    employmentType: z.string().trim().min(1).max(80),
    startedOn: date,
  }),
  'employee.private': employee.extend({
    email: z.email().max(254).nullish(),
    phone: z.string().trim().max(80).nullish(),
    address: z.string().trim().max(500).nullish(),
    birthDate: date.nullish(),
  }),
  'leave.type': z.object({
    name: label,
    dayBasis: z.enum(['calendar', 'weekdays']),
    preventOverlap: z.boolean(),
  }),
  'leave.entitlement': employee.extend({
    leaveTypeId: id,
    year: z.number().int().min(1900).max(9999),
    days: z.number().int().min(0).max(366),
  }),
  'leave.apply': employee.extend({
    leaveTypeId: id,
    startsOn: date,
    endsOn: date,
  }),
  'leave.finalize': target,
  'policy.category': z.object({ name: label }),
  'policy.create': z.object({ name, categoryId: id }),
  'policy.publish': target.extend({
    effectiveOn: date,
    body: z.string().trim().min(1).max(50000),
  }),
  'policy.finalize': target,
  'policy.acknowledge': employee.extend({ versionId: id, fileId: optionalId }),
  'checklist.publish': z.object({
    name,
    kind: z.enum(['onboarding', 'exit']),
    items: z
      .array(
        z.object({
          label: name,
          kind: z.enum([
            'orientation',
            'document',
            'policy',
            'clearance',
            'asset',
            'knowledge',
            'task',
          ]),
          assigneeId: optionalId,
          versionId: optionalId,
        }),
      )
      .min(1)
      .max(40),
  }),
  'onboarding.start': employee.extend({
    checklistId: id,
    assigneeId: optionalId,
  }),
  'exit.start': employee.extend({
    checklistId: id,
    assigneeId: optionalId,
    effectiveOn: date,
    reason: z.string().trim().min(1).max(4000),
  }),
  'checklist.complete': target.extend({ fileId: optionalId }),
  'onboarding.complete': target,
  'exit.review': target,
  'exit.complete': target.extend({
    interview: z.string().trim().max(8000).nullish(),
  }),
  'discipline.create': employee.extend({
    incidentOn: date,
    title: name,
    narrative: note,
    investigatorId: id,
    reviewerId: id,
  }),
  'discipline.submit': target.extend({ outcome: note }),
  'discipline.finalize': target,
  'file.prepare': employee.extend({
    caseId: optionalId,
    name: z.string().trim().min(1).max(180),
    mimeType: z.enum(fileMimeTypes),
  }),
  'file.finalize': target,
}
export type HrAction = keyof typeof hrCommands
