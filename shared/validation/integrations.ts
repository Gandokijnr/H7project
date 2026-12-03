import { z } from 'zod'
import { entityIdSchema } from './common'

export const intakeSource = z.enum([
  'website',
  'meta_ads',
  'whatsapp',
  'events',
  'operations',
  'signing',
])
const eventId = z.string().regex(/^[A-Za-z0-9._:-]{1,160}$/)
export const signingEvent = z.object({ eventId, documentId: entityIdSchema })
export const leadEvent = z
  .object({
    eventId,
    name: z.string().trim().min(1).max(160),
    email: z.email().max(254).optional(),
    phone: z
      .string()
      .trim()
      .regex(/^\+?[0-9 ().-]{8,40}$/)
      .optional(),
  })
  .refine((x) => !!x.email || !!x.phone)
export const calendarEvent = z
  .object({
    eventId,
    group: z.enum(['meeting', 'milestone', 'handover', 'hr_event']),
    recordId: entityIdSchema,
    title: z.string().trim().min(1).max(120),
    start: z.iso.datetime({ offset: true }),
    end: z.iso.datetime({ offset: true }),
    cancel: z.boolean(),
  })
  .refine((value) => Date.parse(value.start) < Date.parse(value.end))
export const integrationAdminInput = z.discriminatedUnion('action', [
  z
    .object({
      action: z.literal('rule'),
      kind: z.string().regex(/^[a-z_]{1,40}$/),
      channel: z.enum(['email', 'whatsapp', 'calendar', 'lead']),
      enabled: z.boolean(),
      template: z.string().trim().max(2000),
      subject: z.string().trim().max(160),
      delay: z.number().int().min(0).max(10080),
      representative: entityIdSchema.nullable(),
    })
    .refine(
      (x) =>
        !x.enabled ||
        (x.channel === 'email'
          ? !!x.subject && !!x.template
          : x.channel !== 'whatsapp' || /^[a-z0-9_]{1,128}$/.test(x.template)),
    ),
  z.object({ action: z.literal('retry'), id: entityIdSchema }),
  z.object({
    action: z.literal('consent'),
    subjectId: entityIdSchema,
    subjectType: z.enum(['customer', 'lead']),
    channel: z.enum(['email', 'whatsapp']),
    allowed: z.boolean(),
    evidence: z.string().trim().min(1).max(300),
  }),
])
