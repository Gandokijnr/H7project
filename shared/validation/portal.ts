import { z } from 'zod'
import { entityIdSchema as id } from './common'
export const portalCommand = z.discriminatedUnion('action', [
  z.object({
    action: z.literal('ticket'),
    kind: z.enum(['request', 'complaint']),
    category: id,
    purchase: id.optional(),
    description: z.string().trim().min(1).max(8000),
  }),
  z.object({
    action: z.literal('reply'),
    id,
    body: z.string().trim().min(1).max(8000),
  }),
  z.object({
    action: z.literal('survey'),
    id,
    questionnaire: id,
    rating: z.number().int().min(1).max(5),
    feedback: z.string().trim().max(8000).optional(),
  }),
  z.object({ action: z.literal('sign'), id, consent: z.literal(true) }),
])
export const portalUpload = z.object({
  id,
  target: z.enum(['purchase', 'ticket']),
})
export const portalStaff = z.discriminatedUnion('action', [
  z.object({ action: z.enum(['invite', 'review']), id }),
  z.object({ action: z.enum(['release', 'access']), id, enabled: z.boolean() }),
  z.object({
    action: z.literal('sla'),
    response: z.number().int().min(1).max(720),
    resolution: z.number().int().min(1).max(2160),
  }),
  z.object({
    action: z.literal('signing'),
    id,
    url: z.url({ protocol: /^https$/ }).max(2048),
    expiry: z.iso.datetime({ offset: true }),
  }),
])
export const signingResult = z.object({
  id,
  digest: z.string().regex(/^[0-9a-f]{64}$/),
  evidence: z.string().regex(/^[A-Za-z0-9._:-]{1,160}$/),
})
