export const reportSections = {
  Projects: 'projects',
  'Marketing and Sales': 'sales',
  Finance: 'finance',
  Administration: 'administration',
  Legal: 'approvals',
  'Document Control': 'administration',
  'Client Relations': 'client-relations',
  'Human Resources': 'hr',
  Operations: 'tasks',
} as const

export interface ReportMetric {
  section: keyof typeof reportSections
  code: string
  label: string
  unit: 'count' | 'percent' | 'NGN'
  current: string | null
  previous: string | null
}

export interface ReportingKpi {
  id: string
  name: string
  description: string
  metric: string
  target: string
  direction: 'at_least' | 'at_most'
  actual: string | null
  status: 'met' | 'missed' | 'no_data'
}

export interface ManagementReport {
  from: string
  to: string
  previousFrom: string
  previousTo: string
  evaluatedAt: string
  metrics: ReportMetric[]
  departments: { name: string; open: number; overdue: number }[]
  work: { id: string; title: string; dueOn: string | null }[]
  kpis: ReportingKpi[]
}

export interface StaffOverview {
  tasks: { id: string; title: string; due_on: string | null }[]
  approvals: { id: string; title: string; approval_due_at: string | null }[]
  notifications: { id: string; created_at: string; kind: string }[]
  leads: { id: string; full_name: string; follow_up_at: string | null }[]
  tickets: { id: string; reference: string; resolution_due_at: string }[]
  kpis: {
    actual_value: number | null
    target_value: number | null
    measure_unit: string | null
    ends_on: string
  }[]
}
