export interface Member {
  id: string
  display_name: string
  department_id: string | null
}
export interface Staff extends Member {
  manager_id: string | null
  active: boolean
}
export interface StaffContext {
  profile: Staff
  permissions: string[]
  globalPermissions: string[]
}
export interface Department {
  id: string
  name: string
  head_id: string | null
}
export interface Role {
  id: string
  name: string
  system_role: boolean
}
export interface Permission {
  code: string
}
export interface RolePermission {
  role_id: string
  permission_code: string
}
export interface RoleAssignment {
  id: string
  staff_id: string
  role_id: string
  scope: string
  scope_id: string | null
}
export interface Definition {
  id: string
  name: string
  department_id: string | null
}
export interface Version {
  id: string
  definition_id: string
  version: number
}
export interface Step {
  version_id: string
  position: number
  name: string
  approver_id: string
  parallel_approver_ids?: string[]
  deadline_hours?: number | null
}
export interface Workflow {
  id: string
  title: string
  status: string
  revision: number
  version_id: string
  requested_by: string
  approver_id: string | null
  current_step: number | null
  pending_approver_ids?: string[]
  approval_due_at?: string | null
  created_at: string
}
export interface History {
  id: string
  action: string
  status: string
  step: number | null
  actor_id: string
  comment?: string | null
  created_at: string
}
export interface LegalReview {
  id: string
  reference: string
  title: string
  body: string
  body_sha256: string
}
export interface Task {
  id: string
  title: string
  assignee_id: string
  created_by: string
  priority: 'low' | 'normal' | 'high' | 'urgent'
  due_on: string | null
  status: string
  created_at: string
}
export interface Comment {
  id: string
  body: string
  author_id: string
  created_at: string
}
export interface Notice {
  id: string
  kind:
    | 'approval_requested'
    | 'workflow_updated'
    | 'task_assigned'
    | 'lead_assigned'
    | 'inspection_reminder'
    | 'finance_due'
    | 'finance_receipt'
    | 'relations_escalation'
    | 'hr_review_reminder'
  read_at: string | null
  created_at: string
  task_id: string | null
  workflow_id: string | null
}
export interface Reference {
  id: string
  record_type: string
  record_id: string
  project_id: string | null
}
export interface AuditEvent {
  id: string
  action: string
  actor_id: string | null
  record_type: string
  created_at: string
  record_id: string | null
  workflow_id: string | null
  previous_values: unknown
  updated_values: unknown
}
export interface SystemSettings {
  organization_name: string
}
export interface CoreResources {
  staff: Staff
  directory: Member
  departments: Department
  roles: Role
  permissions: Permission
  'role-permissions': RolePermission
  assignments: RoleAssignment
  definitions: Definition
  versions: Version
  steps: Step
  workflows: Workflow
  history: History
  approvals: Workflow
  'legal-review': LegalReview
  tasks: Task
  comments: Comment
  notifications: Notice
  references: Reference
  audit: AuditEvent
  settings: SystemSettings
}
