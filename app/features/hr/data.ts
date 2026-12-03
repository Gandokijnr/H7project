import type { HrAction } from '#shared/validation/hr'
import { staffRequest } from '~/features/auth/session'

export interface Employee {
  id: string
  reference: string
  full_name: string
  staff_id: string | null
  department_id: string
  manager_id: string | null
  designation: string
  employment_type: string
  started_on: string
  status: string
}
export interface EmployeePrivate {
  personal_email: string | null
  phone: string | null
  address: string | null
  birth_date: string | null
}
export interface HrFile {
  id: string
  name: string
  case_id: string | null
}
export interface LeaveType {
  id: string
  name: string
  day_basis: string
  prevent_overlap: boolean
}
export interface Leave {
  id: string
  leave_type_id: string
  starts_on: string
  ends_on: string
  days: number
  status: string
  requested_by: string
}
export interface Balance {
  leave_type_id: string
  entitlement_year: number
  entitled: number
  used: number
  reserved: number
  available: number
}
export interface Checklist {
  id: string
  name: string
  kind: 'onboarding' | 'exit'
}
export interface Process {
  id: string
  kind: 'onboarding' | 'exit'
  status: string
  effective_on: string | null
  created_by: string
}
export interface ProcessItem {
  id: string
  process_id: string
  label: string
  kind: string
  completed_at: string | null
  assignee_id: string
}
export interface ExitInterview {
  process_id: string
  notes: string
}
export interface Discipline {
  id: string
  title: string
  narrative: string
  incident_on: string
  status: string
  investigator_id: string
  reviewer_id: string
  outcome: string | null
}
export interface Category {
  id: string
  name: string
}
export interface Policy {
  id: string
  name: string
  category_id: string
}
export interface PolicyVersion {
  id: string
  policy_id: string
  version: number
  effective_on: string
  body: string
  status: string
  author_id: string
}
export interface Ack {
  id: string
  version_id: string
  acknowledged_at: string
}
export interface HrSettings {
  leave_workflow: string | null
  discipline_workflow: string | null
  exit_workflow: string | null
  policy_workflow: string | null
}

export async function hrList<T>(
  resource: string,
  filters: Record<string, string> = {},
) {
  const result: T[] = []
  for (let page = 1; ; page++) {
    const params = new URLSearchParams({
      ...filters,
      page: String(page),
      pageSize: '100',
    })
    const rows = await staffRequest<T[]>(`/api/v1/hr/${resource}?${params}`)
    result.push(...rows)
    if (rows.length < 100) return result
  }
}
export function hrCommand<T = { id: string }>(action: HrAction, body: object) {
  return staffRequest<T>(`/api/v1/hr/commands/${action}`, {
    method: 'POST',
    body,
  })
}
export const nullable = (value: string) => value || null
