import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'

export const projectStatuses = [
  'active',
  'inactive',
  'completed',
  'archived',
] as const
export const unitStatuses = [
  'available',
  'reserved',
  'sold',
  'allocated',
  'handed_over',
  'unavailable',
] as const
export const fileMimeTypes = [
  'application/pdf',
  'image/jpeg',
  'image/png',
  'image/webp',
] as const
export const inventoryFileLimit = 10 * 1024 * 1024
const optionalId = id.nullish()
const reference = z
  .string()
  .trim()
  .toUpperCase()
  .regex(/^[A-Z0-9][A-Z0-9-]{0,39}$/)
const optionalText = (max: number) => z.string().trim().max(max).nullish()

export const inventoryAccess = [
  'projects.view',
  'projects.manage',
  'inventory.view',
  'inventory.manage',
]
export const typeAccess = ['property_types.view', 'property_types.manage']
export const inventoryQuery = paginationSchema.extend({
  page: z.coerce.number().int().min(1).max(100000).default(1),
  project: id.optional(),
  unit: id.optional(),
  type: id.optional(),
  reference: reference.optional(),
  status: z.enum([...projectStatuses, ...unitStatuses]).optional(),
})

export const inventoryCommands = {
  'project.save': z.object({
    id: optionalId,
    reference,
    name: z.string().trim().min(1).max(160),
    location: optionalText(180),
    category: optionalText(120),
    description: optionalText(4000),
    parentId: optionalId,
    managerId: optionalId,
    status: z.enum(['active', 'inactive', 'completed']),
    confirmed: z.boolean(),
  }),
  'project.archive': z.object({ id }),
  'type.save': z.object({
    id: optionalId,
    name: z.string().trim().min(1).max(100),
    active: z.boolean(),
  }),
  'unit.save': z.object({
    id: optionalId,
    projectId: id,
    propertyTypeId: id,
    reference,
    unitNumber: z.string().trim().min(1).max(80),
    building: optionalText(100),
    floor: optionalText(40),
    areaSqm: z
      .string()
      .regex(/^\d{1,10}(\.\d{1,2})?$/)
      .nullish(),
    bedrooms: z.number().int().min(0).max(100).nullish(),
    askingPrice: z.string().regex(/^\d{1,14}(\.\d{1,2})?$/),
    notes: optionalText(4000),
  }),
  'unit.status': z.object({
    id,
    status: z.enum([
      'available',
      'unavailable',
      'sold',
      'allocated',
      'handed_over',
    ]),
  }),
  'unit.reserve': z.object({
    id,
    expiresAt: z.iso.datetime({ offset: true }).nullish(),
  }),
  'unit.cancel': z.object({ id }),
  'reservation.expire': z.object({ projectId: id }),
  'document.prepare': z
    .object({
      projectId: id,
      unitId: optionalId,
      name: z.string().trim().min(1).max(180),
      kind: z.enum(['photo', 'document']),
      mimeType: z.enum(fileMimeTypes),
    })
    .refine(
      (value) => value.kind !== 'photo' || value.mimeType !== 'application/pdf',
    ),
  'document.finalize': z.object({ id }),
}

export type InventoryAction = keyof typeof inventoryCommands
export function isInventoryAction(action: string): action is InventoryAction {
  return Object.hasOwn(inventoryCommands, action)
}
