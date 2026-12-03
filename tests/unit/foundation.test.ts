import { describe, expect, it } from 'vitest'
import { parseRuntimeConfig } from '../../server/core/config'
import { validateInput } from '../../server/core/validation'
import {
  entityIdSchema,
  paginationSchema,
} from '../../shared/validation/common'
import { adminBootstrapSchema } from '../../shared/validation/core'

const development = {
  appEnvironment: 'development',
  supabaseUrl: '',
  supabasePublishableKey: '',
}

describe('runtime configuration', () => {
  it('allows explicitly disconnected development', () => {
    expect(parseRuntimeConfig(development)).toEqual(development)
  })

  it.each(['staging', 'production'])(
    'requires Supabase in %s',
    (appEnvironment) => {
      expect(() =>
        parseRuntimeConfig({ ...development, appEnvironment }),
      ).toThrow('Invalid runtime configuration (supabaseUrl)')
    },
  )

  it('rejects incomplete configuration and private keys without echoing secrets', () => {
    expect(() =>
      parseRuntimeConfig({
        ...development,
        supabaseUrl: 'http://localhost:54321',
      }),
    ).toThrow()
    expect(() =>
      parseRuntimeConfig({
        ...development,
        supabaseUrl: 'http://localhost:54321',
        supabasePublishableKey: 'sb_secret_example',
      }),
    ).toThrow(/^Invalid runtime configuration \(supabasePublishableKey\)/)
  })

  it('accepts an HTTPS staging origin and rejects embedded credentials', () => {
    const staging = {
      appEnvironment: 'staging',
      supabaseUrl: 'https://example.supabase.co',
      supabasePublishableKey: 'sb_publishable_example',
    }
    expect(parseRuntimeConfig(staging)).toEqual(staging)
    expect(() =>
      parseRuntimeConfig({
        ...staging,
        supabaseUrl: 'https://user:password@example.com',
      }),
    ).toThrow()
  })

  it('requires complete server-only credentials when initial setup is enabled', () => {
    expect(() =>
      parseRuntimeConfig({
        ...development,
        adminSetupEmail: 'abahgideon111@gmail.com',
        adminSetupCode: 'a'.repeat(32),
      }),
    ).toThrow('Invalid runtime configuration')
  })
})

describe('shared validation', () => {
  it('coerces query pagination and applies defaults', () => {
    expect(validateInput(paginationSchema, { page: '2' })).toEqual({
      page: 2,
      pageSize: 25,
    })
  })

  it('rejects excessive page sizes and invalid IDs', () => {
    expect(() => validateInput(paginationSchema, { pageSize: 101 })).toThrow(
      'Invalid request input.',
    )
    expect(() => validateInput(entityIdSchema, 'invalid')).toThrow(
      'Invalid request input.',
    )
  })

  it('requires a strong password and high-entropy setup code for bootstrap', () => {
    const request = {
      email: 'abahgideon111@gmail.com',
      displayName: 'First administrator',
      password: 'SufficientPass123/',
      setupCode: 'a'.repeat(32),
    }
    expect(adminBootstrapSchema.safeParse(request).success).toBe(true)
    expect(
      adminBootstrapSchema.safeParse({
        ...request,
        password: 'short',
      }).success,
    ).toBe(false)
    expect(
      adminBootstrapSchema.safeParse({
        ...request,
        setupCode: 'short',
      }).success,
    ).toBe(false)
  })
})
