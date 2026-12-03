import { z } from 'zod'
import { entityIdSchema } from './common'
import { reportSections } from '../contracts/reporting'

export const reportingSection = z.enum(
  Object.keys(reportSections) as (keyof typeof reportSections)[],
)
export const reportFormat = z.enum(['pdf', 'csv', 'xlsx'])
const period = { from: z.iso.date(), to: z.iso.date() }
function validPeriod({ from, to }: { from: string; to: string }) {
  return from <= to
}
export const reportQuery = z
  .object({
    ...period,
    project: entityIdSchema.optional(),
    department: entityIdSchema.optional(),
    staff: entityIdSchema.optional(),
    type: entityIdSchema.optional(),
    status: z.enum(['pending', 'verified', 'rejected']).optional(),
    section: reportingSection.optional(),
    format: reportFormat.optional(),
  })
  .refine(validPeriod)

export const kpiMetrics = {
  leads: 'Leads acquired',
  conversions: 'Leads converted to customers',
  conversion: 'Lead conversion rate (%)',
  contracted: 'Active contracted value (NGN)',
  collections: 'Net verified collections (NGN)',
  complaints: 'Complaints received',
  issued: 'Documents issued',
  task_completion: 'Task completion rate (%)',
  approved_employee_kpis: 'Approved employee KPI results',
  employee_kpis_at_target: 'Employee KPIs at or above target (%)',
} as const

export const reportingKpiInput = z
  .object({
    id: entityIdSchema.optional(),
    name: z.string().trim().min(1).max(120),
    description: z.string().trim().min(1).max(500),
    metric: z.enum(Object.keys(kpiMetrics) as (keyof typeof kpiMetrics)[]),
    target: z.string().regex(/^-?\d{1,20}(\.\d{1,4})?$/),
    direction: z.enum(['at_least', 'at_most']),
    departmentId: entityIdSchema,
    ...period,
  })
  .refine(validPeriod)
