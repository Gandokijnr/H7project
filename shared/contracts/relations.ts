export interface RelationsCustomer {
  id: string
  full_name: string
  officer_id: string | null
  phone: string | null
  email: string | null
}
export interface RelationsCategory {
  id: string
  name: string
  active: boolean
}
export interface RelationsProperty {
  id: string
  reference: string
  project_id: string
  project_name: string
  status: string
}
export interface RelationsTicket {
  id: string
  reference: string
  customer_id: string
  kind: 'complaint' | 'request'
  status: 'open' | 'assigned' | 'in_progress' | 'resolved' | 'closed'
  revision: number
  department_id: string
  assignee_id: string | null
  resolution_due_at: string
  response_due_at: string | null
  description: string
  priority: string
  category_id: string
  resolution: string | null
  unit_id: string | null
  project_id: string | null
}
export interface RelationsCommunication {
  id: string
  channel: string
  visibility: 'internal' | 'customer'
  body: string
  occurred_at: string
  recorded_by: string | null
  document_id: string | null
  category_id: string | null
}
export interface RelationsEscalation {
  id: string
  recipient_id: string
  reason: string
  created_at: string
  workflow_id: string | null
}
export interface RelationsRule {
  id: string
  deadline: string
  priority: string | null
  category_id: string | null
  department_id: string | null
  supervisor_id: string
  active: boolean
}
export interface RelationsQuestionnaire {
  id: string
  name: string
  rating_prompt: string
  feedback_prompt: string
}
export interface RelationsSurvey {
  id: string
  questionnaire_id: string
  rating: number
  feedback: string | null
  submitted_at: string
}
export interface RelationsAttachment {
  document_id: string
}
export interface RelationsTicketHistory {
  id: string
  status: string
  notes: string | null
  actor_id: string
  created_at: string
}
