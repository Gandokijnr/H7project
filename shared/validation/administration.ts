import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'
import { fileMimeTypes } from './inventory'

export const adminAccess = [
  'admin.view',
  'admin.manage',
  'admin.kyc',
  'admin.kyc_review',
  'admin.documents',
  'admin.issue',
  'admin.allocate',
  'admin.handover',
]
export const documentKinds = [
  'offer_letter',
  'application_form',
  'allocation_letter',
  'payment_acknowledgment',
  'legal_agreement',
  'other',
] as const
export const templateFields = [
  'customer_name',
  'customer_address',
  'project_name',
  'property_type',
  'unit_number',
  'purchase_price',
  'payment_terms',
  'amount_paid',
  'outstanding_balance',
  'document_reference',
  'issue_date',
  'authorized_signatory',
] as const
const optionalId = id.nullish()
const target = z.object({ id })
const reason = z.string().trim().min(1).max(1000)
const date = z.iso.date()
const templateBody = z
  .string()
  .min(1)
  .max(20000)
  .refine((body) => {
    const stripped = body.replace(
      /\{\{\s*([a-z_]+)\s*\}\}/g,
      (tag, key: string) =>
        templateFields.some((field) => field === key) ? '' : tag,
    )
    return !!body.trim() && !/\{\{|\}\}/.test(stripped)
  })
export const adminCommands = {
  'customer.address': target.extend({
    address: z.string().trim().max(1000).nullish(),
  }),
  'type.save': z.object({
    id: optionalId,
    name: z.string().trim().min(1).max(100),
    required: z.boolean(),
    active: z.boolean(),
  }),
  'kyc.prepare': z.object({
    customerId: id,
    typeId: id,
    name: z.string().trim().min(1).max(180),
    mimeType: z.enum(fileMimeTypes),
  }),
  'kyc.finalize': target,
  'kyc.review': target
    .extend({
      status: z.enum(['verified', 'rejected']),
      reason: reason.nullish(),
    })
    .refine((row) => row.status !== 'rejected' || !!row.reason),
  'template.publish': z.object({
    id: optionalId,
    name: z.string().trim().min(1).max(120),
    kind: z.enum(documentKinds),
    body: templateBody,
    prefix: z
      .string()
      .trim()
      .toUpperCase()
      .regex(/^[A-Z][A-Z0-9-]{0,15}$/),
    yearFormat: z.enum(['none', 'yy', 'yyyy']),
    padding: z.number().int().min(1).max(12),
    workflowVersionId: id,
    signatoryId: id,
  }),
  'document.draft': z.object({
    customerId: id,
    versionId: id,
    documentDate: date,
    purchaseId: optionalId,
    offerId: optionalId,
    allocationId: optionalId,
    paymentId: optionalId,
    supersedesId: optionalId,
  }),
  'document.submit': target,
  'document.issue': target,
  'document.reject': target,
  'document.archive': target.extend({ reason }),
  'rule.save': z.object({
    projectId: id,
    minimumPaidPercent: z
      .string()
      .regex(/^\d{1,3}(\.\d{1,2})?$/)
      .refine((value) => Number(value) <= 100),
    requireKyc: z.boolean(),
    workflowVersionId: optionalId,
  }),
  'allocation.request': target,
  'allocation.resolve': target
    .extend({
      status: z.enum(['allocated', 'rejected']),
      reason: reason.nullish(),
    })
    .refine((row) => row.status !== 'rejected' || !!row.reason),
  'handover.save': target.extend({
    status: z.enum(['planned', 'ready', 'recorded', 'cancelled']),
    scheduledOn: date.nullish(),
    notes: z.string().trim().max(2000).nullish(),
  }),
}
export type AdminAction = keyof typeof adminCommands
export function isAdminAction(action: string): action is AdminAction {
  return Object.hasOwn(adminCommands, action)
}
export const adminQuery = paginationSchema.extend({
  page: z.coerce.number().int().min(1).max(100000).default(1),
  id: id.optional(),
  parent: id.optional(),
})
