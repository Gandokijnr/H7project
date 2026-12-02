import { createClient } from '@supabase/supabase-js'
import type { H3Event } from 'h3'
import { ApiError } from './api'
import { parseRuntimeConfig } from './config'

export function createSupabaseClient(event: H3Event, accessToken?: string) {
  const config = parseRuntimeConfig(useRuntimeConfig(event))
  if (!config.supabaseUrl) throw new ApiError('UNAVAILABLE')
  return makeClient(
    config.supabaseUrl,
    config.supabasePublishableKey,
    accessToken,
  )
}

export function createSupabaseAdmin(event: H3Event) {
  const config = parseRuntimeConfig(useRuntimeConfig(event))
  if (!config.supabaseUrl || !config.supabaseSecretKey || !config.appOrigin)
    throw new ApiError('UNAVAILABLE')
  return {
    admin: makeClient(config.supabaseUrl, config.supabaseSecretKey),
    origin: config.appOrigin,
  }
}

function makeClient(url: string, key: string, accessToken?: string) {
  return createClient(url, key, {
    ...(accessToken ? { accessToken: async () => accessToken } : {}),
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
    global: {
      fetch(input, init) {
        const timeout = AbortSignal.timeout(5000)
        const signal = init?.signal
          ? AbortSignal.any([init.signal, timeout])
          : timeout
        return fetch(input, { ...init, signal })
      },
    },
  })
}
