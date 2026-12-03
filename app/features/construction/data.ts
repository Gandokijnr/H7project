import type { ConstructionAction } from '#shared/validation/construction'
import type { ProjectFile } from '#shared/contracts/inventory'
import { staffRequest } from '~/features/auth/session'
export interface ConstructionFile extends ProjectFile {
  storage_scope: 'inventory' | 'construction'
  file_version: number
  classification: string | null
  previous_id: string | null
}
export async function constructionList<T>(resource: string, projectId: string) {
  const result: T[] = []
  for (let page = 1; ; page++) {
    const params = new URLSearchParams({
      project: projectId,
      page: String(page),
      pageSize: '100',
    })
    const rows = await staffRequest<T[]>(
      `/api/v1/construction/${resource}?${params}`,
    )
    result.push(...rows)
    if (rows.length < 100) return result
  }
}
export function constructionCommand(
  action: ConstructionAction,
  projectId: string,
  body: object,
) {
  return staffRequest<{ id: string }>(
    `/api/v1/construction/commands/${action}`,
    { method: 'POST', body: { ...body, projectId } },
  )
}
export interface Stage {
  id: string
  position: number
  name: string
}
export interface Milestone {
  id: string
  stage_id: string
  name: string
  building: string | null
  unit_id: string | null
  owner_id: string
  planned_start: string
  planned_finish: string
  actual_start: string | null
  actual_finish: string | null
  dependency_id: string | null
  overlap_approved: boolean
  weight: number
  progress: number
}
export interface Defect {
  id: string
  category: string
  description: string
  unit_id: string | null
  owner_id: string
  severity: string
  due_on: string
  status: string
}
export interface Submission {
  id: string
  kind: string
  title: string
  status: string
  author_id: string
  workflow_id: string | null
  period_start: string
  period_end: string
  details: Record<string, string | null>
  review_notes: string | null
}
export interface Summary {
  progress: number | null
  upcoming: number
  delayed: number
  pending_reports: number
  open_defects: number
  stage_progress: Record<string, number>
  building_progress: Record<string, number>
  unit_progress: Record<string, number>
}
export interface Handover {
  id: string
  allocation_id: string
  scheduled_on: string | null
  status: string
  construction_workflow_id: string | null
  construction_completed_at: string | null
  unit_id: string
  review_status: string | null
  ready_to_complete: boolean
}
export interface HandoverPolicy {
  minimum_paid_percent: number
  checklist: string[]
  required_document_kinds: string[]
  workflow_version_id: string
}
