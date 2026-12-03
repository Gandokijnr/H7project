import type { H3Event } from 'h3'
import { ApiError } from '../../core/api'
import { requireUser } from '../../core/auth'
import { databaseResult } from '../core/database'

export async function requireCustomer(event: H3Event) {
  const credentials = await requireUser(event)
  if (!databaseResult(await credentials.supabase.rpc('portal_session')))
    throw new ApiError('FORBIDDEN')
  return credentials.supabase
}
export function approvedSigningUrl(value: string) {
  const url = new URL(value)
  if (
    url.protocol !== 'https:' ||
    url.origin !== process.env.HALL7_SIGNING_ORIGIN ||
    url.username ||
    url.password
  ) {
    throw new ApiError('INVALID_INPUT')
  }
  return url.href
}
