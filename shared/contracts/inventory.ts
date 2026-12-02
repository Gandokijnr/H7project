import type {
  fileMimeTypes,
  projectStatuses,
  unitStatuses,
} from '../validation/inventory'

export type ProjectStatus = (typeof projectStatuses)[number]
export type UnitStatus = (typeof unitStatuses)[number]
export type FileMime = (typeof fileMimeTypes)[number]
export interface Project {
  id: string
  reference: string
  name: string
  location: string | null
  description: string | null
  category: string | null
  parent_id: string | null
  manager_id: string | null
  status: ProjectStatus
  confirmed: boolean
  created_at: string
  updated_at: string
}
export interface Availability {
  project_id: string
  available: number
  reserved: number
  sold: number
  unavailable: number
}
export interface PropertyType {
  id: string
  name: string
  active: boolean
}
export interface Unit {
  id: string
  project_id: string
  reference: string
  unit_number: string
  property_type_id: string
  building: string | null
  floor: string | null
  area_sqm: string | null
  bedrooms: number | null
  asking_price: string
  status: UnitStatus
  notes: string | null
}
export interface ProjectFile {
  id: string
  project_id: string
  unit_id: string | null
  name: string
  kind: 'photo' | 'document'
  mime_type: FileMime
}
export interface Activity {
  id: string
  action: string
  actor_id: string | null
  record_type: string
  record_id: string
  previous_values: Record<string, unknown> | null
  updated_values: Record<string, unknown> | null
  created_at: string
}
export interface Reservation {
  id: string
  unit_id: string
  status: string
  expires_at: string | null
}
export interface InventoryResources {
  projects: Project
  availability: Availability
  types: PropertyType
  units: Unit
  activity: Activity
  files: ProjectFile
  reservations: Reservation
}
