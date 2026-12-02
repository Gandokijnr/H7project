import type { activityKinds, sources, stages } from '../validation/sales'

export type Source = (typeof sources)[number]
export type Stage = (typeof stages)[number]
export type ActivityKind = (typeof activityKinds)[number]
export interface Lead {
  id: string
  full_name: string
  phone: string | null
  email: string | null
  source: Source
  project_id: string | null
  property_type_id: string | null
  unit_id: string | null
  budget: string | null
  estimated_value: string | null
  representative_id: string | null
  score: number
  criterion_ids: string[]
  stage: Stage
  follow_up_at: string | null
  last_contacted_at: string | null
  notes: string | null
  created_at: string
  stage_at: string
}
export interface SalesActivity {
  details: {
    previous_id?: string | null
    representative_id?: string | null
  } | null
  id: string
  actor_id: string
  kind: string
  body: string
  created_at: string
  original_lead_id: string
}
export interface Inspection {
  id: string
  lead_id: string
  project_id: string
  representative_id: string
  scheduled_at: string
  status: 'booked' | 'conducted' | 'cancelled' | 'no_show'
  attended: boolean | null
  outcome: string | null
  follow_up_notes: string | null
}
export interface Criterion {
  id: string
  name: string
  points: number
  active: boolean
}
export interface SalesSettings {
  qualification_threshold: number
  offer_version_id: string | null
}
export interface Probability {
  stage: Stage
  probability: number
}
export interface Offer {
  id: string
  unit_id: string
  workflow_id: string
  workflow_instances: { status: string } | null
}
export interface Customer {
  id: string
  lead_id: string
  full_name: string
  phone: string | null
  email: string | null
}
export interface CustomerProperty {
  property_units: { reference: string } | null
  customer_id: string
  unit_id: string
}
export interface Dashboard {
  total: number
  new_leads: number
  assigned: number
  overdue: number
  upcoming: number
  qualified: number
  disqualified: number
  age_0_7: number
  age_8_30: number
  age_over_30: number
  forecast: string
  funnel: Partial<Record<Stage, number>>
  sources: { source: Source; total: number; qualified: number }[]
  representatives: {
    representative_id: string
    total: number
    qualified: number
    overdue: number
  }[]
}
export interface SalesResources {
  leads: Lead
  activities: SalesActivity
  inspections: Inspection
  criteria: Criterion
  settings: SalesSettings
  probabilities: Probability
  offers: Offer
  customers: Customer
  properties: CustomerProperty
}
