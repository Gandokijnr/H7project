import type { documentKinds } from '../validation/administration'

export type DocumentKind = (typeof documentKinds)[number]
export interface Portfolio {
  customer: {
    id: string
    full_name: string
    phone: string | null
    email: string | null
    address: string | null
    lead_id: string
  }
  lead: {
    id: string
    stage: string
    source: string
    representative_id: string | null
    last_contacted_at: string | null
  } | null
  properties: {
    id: string
    reference: string
    status: string
    project: string
  }[]
  offers: { id: string; unit: string; price: string | null }[]
}
export interface KycType {
  id: string
  name: string
  required: boolean
  active: boolean
}
export interface KycFile {
  id: string
  type_id: string
  customer_id: string
  previous_id: string | null
  name: string
  uploaded_by: string
  uploaded_at: string
  current_version: boolean
  status: 'pending' | 'verified' | 'rejected'
  reviewed_by: string | null
  rejection_reason: string | null
}
export interface AdminTemplate {
  id: string
  name: string
  kind: DocumentKind
}
export interface TemplateVersion {
  id: string
  template_id: string
  version: number
  body: string
  prefix: string
  year_format: 'none' | 'yy' | 'yyyy'
  padding: number
  workflow_version_id: string
  signatory_id: string
  approved_by: string
}
export interface AdminDocument {
  id: string
  customer_id: string
  kind: DocumentKind
  title: string
  reference: string
  body: string
  body_sha256?: string
  supersedes_id?: string | null
  document_date: string
  version_id: string
  status: 'draft' | 'submitted' | 'issued' | 'rejected' | 'archived'
  issued_at: string | null
  workflow_id: string | null
  review_status: string | null
  created_at: string
  author_id: string
}
export interface AllocationRule {
  project_id: string
  minimum_paid_percent: string
  require_kyc: boolean
  workflow_version_id: string | null
}
export interface Allocation {
  can_post: boolean
  id: string
  purchase_id: string
  project_id: string
  unit_id: string
  status: 'pending' | 'allocated' | 'rejected'
  workflow_id: string | null
  review_status: string | null
  created_at: string
  rule_snapshot: { minimum_paid_percent: number; require_kyc: boolean }
}
export interface Handover {
  id: string
  allocation_id: string
  status: 'planned' | 'ready' | 'recorded' | 'cancelled'
  scheduled_on: string | null
  notes: string | null
}
export interface AdminResources {
  customers: { id: string; full_name: string }
  'kyc-types': KycType
  kyc: KycFile
  templates: AdminTemplate
  versions: TemplateVersion
  documents: AdminDocument
  rules: AllocationRule
  allocations: Allocation
  handovers: Handover
  history: {
    id: string
    actor_id: string | null
    action: string
    created_at: string
  }
}
export interface AdminDashboard {
  legal_reviews: number
  pending_approvals: number
  overdue_approvals: number
  documents: number
  kyc: number
  issued: number
  allocations: number
  completed: number
  attention: number
}
