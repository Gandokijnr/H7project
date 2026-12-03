import type { SupabaseClient } from '@supabase/supabase-js'
import type { z } from 'zod'
import type { ManagementReport } from '../../../shared/contracts/reporting'
import type { reportQuery } from '../../../shared/validation/reporting'
import { databaseResult } from '../core/database'

export async function loadManagementReport(
  supabase: SupabaseClient,
  query: z.infer<typeof reportQuery>,
) {
  const report: ManagementReport = databaseResult(
    await supabase.rpc('management_report', {
      from_date: query.from,
      to_date: query.to,
      project_key: query.project,
      department_key: query.department,
      staff_key: query.staff,
      type_key: query.type,
      payment_status: query.status,
      report_section: query.section,
    }),
  )
  if (query.section) {
    report.metrics = report.metrics.filter(
      (metric) => metric.section === query.section,
    )
    if (query.section !== 'Operations') report.departments = []
    report.kpis = report.kpis.filter((kpi) =>
      report.metrics.some((metric) => metric.code === kpi.metric),
    )
  }
  return report
}
