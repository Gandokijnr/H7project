import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import type { ApiSuccess } from '#shared/contracts/api'

let client: Promise<SupabaseClient> | undefined
export function portalAuth() {
  if (!import.meta.client)
    throw new Error('Customer sign-in requires a browser.')
  client ??= $fetch<ApiSuccess<{ url: string; key: string }>>(
    '/api/v1/auth/config',
  )
    .then(({ data }) =>
      createClient(data.url, data.key, {
        auth: {
          flowType: 'pkce',
          detectSessionInUrl: false,
          storage: sessionStorage,
          storageKey: 'sb-hall7-customer-auth-token',
        },
      }),
    )
    .catch((error: unknown) => {
      client = undefined
      throw error
    })
  return client
}
export async function portalRequest<T>(
  path: string,
  options?: { method: 'POST'; body: object; mime?: string },
) {
  const { data } = await (await portalAuth()).auth.getSession()
  if (!data.session) throw new Error('Sign in to your customer account.')
  const response = await $fetch<ApiSuccess<T>>('/api/v1/portal' + path, {
    method: options?.method,
    body: options?.body,
    headers: {
      authorization: 'Bearer ' + data.session.access_token,
      ...(options?.mime ? { 'content-type': options.mime } : {}),
    },
  })
  return response.data
}
