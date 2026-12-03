import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { defineStore } from 'pinia'
import type { ApiSuccess } from '#shared/contracts/api'
import type { StaffContext } from '#shared/contracts/core'

let clientPromise: Promise<SupabaseClient> | undefined
export function staffAuth() {
  if (!import.meta.client)
    throw new Error('Staff authentication requires a browser.')
  clientPromise ??= $fetch<ApiSuccess<{ url: string; key: string }>>(
    '/api/v1/auth/config',
  )
    .then(({ data }) => {
      if (!data.url || !data.key)
        throw new Error('Staff authentication is unavailable.')
      return createClient(data.url, data.key, {
        auth: {
          flowType: 'pkce',
          detectSessionInUrl: false,
          storage: sessionStorage,
        },
      })
    })
    .catch((error: unknown) => {
      clientPromise = undefined
      throw error
    })
  return clientPromise
}

export async function staffRequest<T>(
  path: string,
  options?: { method: 'POST'; body?: object },
) {
  const { data } = await (await staffAuth()).auth.getSession()
  if (!data.session) throw new Error('Sign in to continue.')
  const response = await $fetch<ApiSuccess<T>>(path, {
    ...options,
    headers: { authorization: `Bearer ${data.session.access_token}` },
  })
  return response.data
}

export const useStaffSession = defineStore('staffSession', () => {
  const context = ref<StaffContext | null>(null)

  async function restore() {
    try {
      context.value = await staffRequest<StaffContext>('/api/v1/auth/session')
    } catch {
      context.value = null
    }
    return context.value
  }

  async function finishSignIn() {
    if (!(await restore())) {
      try {
        context.value = await staffRequest<StaffContext>('/api/v1/auth/claim', {
          method: 'POST',
        })
      } catch {
        await logout()
        throw new Error(
          'This account has no active staff profile or invitation. The first administrator may already have been registered.',
        )
      }
    }
  }

  async function login(email: string, password: string) {
    const { error } = await (
      await staffAuth()
    ).auth.signInWithPassword({ email, password })
    if (error) throw new Error('Unable to sign in with those credentials.')
    await finishSignIn()
  }

  async function logout(scope: 'local' | 'global' = 'local') {
    const { error } = await (await staffAuth()).auth.signOut({ scope })
    if (error && scope === 'global')
      throw new Error('Global sign-out failed. Try again.')
    context.value = null
  }

  return { context, restore, finishSignIn, login, logout }
})
