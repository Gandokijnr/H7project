import { z } from 'zod'
import { entityIdSchema as id, paginationSchema } from './common'
import { fileMimeTypes } from './inventory'

export const financeAccess = [
  'finance.view',
  'finance.manage',
  'finance.record',
  'finance.verify',
]
export const installmentKinds = ['deposit', 'installment', 'full'] as const
export const paymentKinds = ['payment', 'refund', 'reversal'] as const
const money = z.string().regex(/^\d{1,14}(\.\d{1,2})?$/)
const date = z.iso.date()
const reason = z.string().trim().min(1).max(1000)
const target = z.object({ id })
const optionalId = id.nullish()
const line = z.object({
  description: z.string().trim().min(1).max(180),
  amount: money,
})
export const financeCommands = {
  'settings.save': z.object({
    contractVersionId: optionalId,
    paymentVersionId: optionalId,
  }),
  'method.save': z.object({
    id: optionalId,
    name: z.string().trim().min(1).max(100),
    active: z.boolean(),
  }),
  'purchase.create': z.object({
    customerId: id,
    unitId: id,
    agreedPrice: money,
    discount: money.nullish(),
    purchasedOn: date,
    terms: z.string().trim().min(1).max(2000),
    schedule: z
      .array(
        z.object({
          label: z.string().trim().min(1).max(160),
          kind: z.enum(installmentKinds),
          dueOn: date,
          amount: money,
        }),
      )
      .min(1)
      .max(60),
  }),
  'purchase.submit': target,
  'purchase.activate': target,
  'purchase.cancel': target.extend({ reason }),
  'invoice.create': z.object({
    purchaseId: id,
    installmentId: id,
    issuedOn: date,
    dueOn: date.nullish(),
    lines: z.array(line).min(1).max(30),
  }),
  'invoice.void': target.extend({ reason }),
  'payment.record': z
    .object({
      purchaseId: id,
      kind: z.enum(paymentKinds),
      amount: money,
      paidOn: date,
      methodId: id,
      reference: z
        .string()
        .trim()
        .toUpperCase()
        .regex(/^[A-Z0-9][A-Z0-9 ._:/-]{0,119}$/),
      originalId: optionalId,
      reason: reason.nullish(),
    })
    .refine((row) =>
      row.kind === 'payment'
        ? !row.originalId
        : !!row.originalId && !!row.reason,
    ),
  'payment.submit': target,
  'payment.settle': target.extend({ status: z.enum(['verified', 'rejected']) }),
  'receipt.reissue': target.extend({ reason }),
  'evidence.prepare': target.extend({
    name: z.string().trim().min(1).max(180),
    mimeType: z.enum(fileMimeTypes),
  }),
  'evidence.finalize': target,
}
export type FinanceAction = keyof typeof financeCommands
export function isFinanceAction(action: string): action is FinanceAction {
  return Object.hasOwn(financeCommands, action)
}
export const financeQuery = paginationSchema
  .extend({
    page: z.coerce.number().int().min(1).max(100000).default(1),
    id: id.optional(),
    parent: id.optional(),
    customer: id.optional(),
    project: id.optional(),
    unit: id.optional(),
    from: date.optional(),
    to: date.optional(),
  })
  .refine(({ from, to }) => !from || !to || from <= to)
