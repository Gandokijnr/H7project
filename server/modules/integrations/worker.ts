import type { SupabaseClient } from '@supabase/supabase-js'
import { databaseResult } from '../core/database'
import {
  ProviderFailure,
  getMetaLead,
  sendEmail,
  sendWhatsApp,
  syncCalendar,
} from './providers'

interface Job {
  id: string
  lease: string
  channel: string
  payload: { metaId?: string }
}
export async function runIntegrations(db: SupabaseClient) {
  databaseResult(await db.rpc('integration_schedule'))
  const jobs: Job[] = databaseResult(await db.rpc('integration_claim')) ?? []
  await Promise.all(
    jobs.map(async (job) => {
      const key = { job: job.id, token: job.lease }
      let reference: string | null = null
      let failure: string | null = null
      let retryable = false
      try {
        if (job.channel === 'lead') {
          const normalized = job.payload.metaId
            ? await getMetaLead(job.payload.metaId)
            : undefined
          databaseResult(
            await db.rpc('integration_capture', { ...key, normalized }),
          )
          return
        }
        const message = databaseResult(await db.rpc('integration_render', key))
        if (!message) throw new ProviderFailure('delivery_ineligible')
        if (job.channel === 'email')
          reference = await sendEmail(job.id, message)
        if (job.channel === 'whatsapp') reference = await sendWhatsApp(message)
        if (job.channel === 'calendar') reference = await syncCalendar(message)
      } catch (error) {
        if (error instanceof ProviderFailure) {
          failure = error.code
          retryable = error.retryable
        } else {
          failure =
            job.channel === 'whatsapp' ? 'outcome_unknown' : 'processing_error'
          retryable = job.channel !== 'whatsapp'
        }
      }
      databaseResult(
        await db.rpc('integration_finish', {
          ...key,
          external_ref: reference,
          failure,
          retryable,
        }),
      )
    }),
  )
  return { handled: jobs.length }
}
