import { getHeader } from 'h3'
import { z } from 'zod'
import { ApiError, apiHandler } from '../../../../core/api'
import { createSupabaseAdmin } from '../../../../core/supabase'
import { validateInput } from '../../../../core/validation'
import { databaseResult } from '../../../../modules/core/database'
import {
  boundedIntegrationBody,
  integrationJson,
} from '../../../../modules/integrations/request'
import { checkMeta } from '../../../../modules/integrations/security'

const id = z.string().regex(/^[A-Za-z0-9._=:+/-]{1,150}$/)
const packet = z.object({
  object: z.string(),
  entry: z
    .array(
      z.object({
        id: z.string(),
        changes: z
          .array(
            z.object({
              field: z.string(),
              value: z.object({
                leadgen_id: z
                  .string()
                  .regex(/^\d{1,40}$/)
                  .optional(),
                metadata: z.object({ phone_number_id: z.string() }).optional(),
                contacts: z
                  .array(
                    z.object({
                      wa_id: z.string(),
                      profile: z.object({ name: z.string() }),
                    }),
                  )
                  .optional(),
                messages: z
                  .array(z.object({ id, from: z.string(), type: z.string() }))
                  .optional(),
                statuses: z
                  .array(
                    z.object({
                      id,
                      status: z.enum([
                        'sent',
                        'delivered',
                        'read',
                        'failed',
                        'deleted',
                      ]),
                      timestamp: z.string().regex(/^\d{10}$/),
                    }),
                  )
                  .optional(),
              }),
            }),
          )
          .max(100),
      }),
    )
    .max(100),
})

export default apiHandler('integrations.meta.ingest', async (event) => {
  const body = await boundedIntegrationBody(event)
  if (
    !checkMeta(
      process.env.HALL7_META_APP_SECRET ?? '',
      body,
      getHeader(event, 'x-hub-signature-256') ?? '',
    )
  )
    throw new ApiError('UNAUTHENTICATED')
  const input = validateInput(packet, integrationJson(body))
  const { admin } = createSupabaseAdmin(event)
  async function accept(source: string, eventId: string, data: object) {
    const result = await admin.rpc('integration_intake', {
      source_key: source,
      event_id: eventId,
      data,
    })
    if (result.error?.code === '42501') return
    if (databaseResult(result) === 'limited') throw new ApiError('RATE_LIMITED')
  }
  for (const entry of input.entry) {
    for (const { field, value } of entry.changes) {
      if (
        input.object === 'page' &&
        entry.id === process.env.HALL7_META_PAGE_ID &&
        field === 'leadgen' &&
        value.leadgen_id
      ) {
        await accept('meta_ads', value.leadgen_id, { metaId: value.leadgen_id })
      }
      if (
        input.object === 'whatsapp_business_account' &&
        field === 'messages' &&
        value.metadata?.phone_number_id &&
        value.metadata.phone_number_id === process.env.HALL7_WHATSAPP_PHONE_ID
      ) {
        for (const status of value.statuses ?? []) {
          databaseResult(
            await admin.rpc('integration_delivery', {
              event_id: [status.id, status.status, status.timestamp].join(':'),
              external_id: status.id,
              outcome: 'whatsapp.' + status.status,
              occurred_at: new Date(
                Number(status.timestamp) * 1000,
              ).toISOString(),
              provider: 'whatsapp_delivery',
            }),
          )
        }
        for (const message of value.messages ?? []) {
          if (
            message.type !== 'text' ||
            !/^[1-9][0-9]{7,14}$/.test(message.from)
          )
            continue
          const name = value.contacts
            ?.find((contact) => contact.wa_id === message.from)
            ?.profile.name.trim()
          await accept('whatsapp', message.id, {
            name: name?.slice(0, 160) || 'WhatsApp inquiry',
            phone: '+' + message.from,
          })
        }
      }
    }
  }
  return { received: true }
})
