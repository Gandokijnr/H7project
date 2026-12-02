import { getRequestHeader, type H3Event } from 'h3'
import { ApiError } from './api'
import { createSupabaseClient } from './supabase'

export async function requireUser(event: H3Event) {
  const authorization = getRequestHeader(event, 'authorization')
  const token = /^Bearer ([^\s,]+)$/i.exec(authorization ?? '')?.[1]
  if (!token) throw new ApiError('UNAUTHENTICATED')

  const auth = createSupabaseClient(event).auth
  const { data, error } = await auth.getUser(token)
  if (error && (!error.status || error.status === 429 || error.status >= 500)) {
    throw new ApiError('UNAVAILABLE')
  }
  if (error || !data.user || data.user.is_anonymous)
    throw new ApiError('UNAUTHENTICATED')
  return { user: data.user, supabase: createSupabaseClient(event, token) }
}
