import { z } from 'zod'

const runtimeSchema = z
  .object({
    appEnvironment: z.enum(['development', 'staging', 'production']),
    supabaseUrl: z.union([z.url({ protocol: /^https?$/ }), z.literal('')]),
    supabasePublishableKey: z.union([
      z.string().regex(/^sb_publishable_[\w-]+$/),
      z.literal(''),
    ]),
    supabaseSecretKey: z
      .union([z.string().regex(/^sb_secret_[\w-]+$/), z.literal('')])
      .optional(),
    appOrigin: z
      .union([z.url({ protocol: /^https?$/ }), z.literal('')])
      .optional(),
    adminSetupEmail: z.union([z.email().max(254), z.literal('')]).optional(),
    adminSetupCode: z
      .union([z.string().min(32).max(256), z.literal('')])
      .optional(),
  })
  .superRefine((config, ctx) => {
    const { appEnvironment, supabaseUrl, supabasePublishableKey } = config
    const { supabaseSecretKey, appOrigin, adminSetupEmail, adminSetupCode } =
      config
    if (
      adminSetupCode &&
      (!adminSetupEmail || !supabaseUrl || !supabaseSecretKey || !appOrigin)
    ) {
      ctx.addIssue({
        code: 'custom',
        path: ['adminSetupCode'],
        message: 'Supply the admin setup email and server credentials',
      })
    }
    if (supabaseSecretKey && (!supabaseUrl || !appOrigin)) {
      ctx.addIssue({
        code: 'custom',
        path: ['appOrigin'],
        message: 'Supply the invitation origin',
      })
    }
    if (appOrigin && URL.canParse(appOrigin)) {
      const url = new URL(appOrigin)
      if (
        url.origin !== appOrigin ||
        (appEnvironment !== 'development' && url.protocol !== 'https:')
      ) {
        ctx.addIssue({
          code: 'custom',
          path: ['appOrigin'],
          message: 'Supply an application origin',
        })
      }
    }
    if (
      Boolean(supabaseUrl) !== Boolean(supabasePublishableKey) ||
      (appEnvironment !== 'development' && !supabaseUrl)
    ) {
      ctx.addIssue({
        code: 'custom',
        path: ['supabaseUrl'],
        message: 'Supply both Supabase settings',
      })
    }
    if (supabaseUrl && URL.canParse(supabaseUrl)) {
      const url = new URL(supabaseUrl)
      if (
        url.username ||
        url.password ||
        url.pathname !== '/' ||
        url.search ||
        url.hash ||
        (appEnvironment !== 'development' && url.protocol !== 'https:')
      ) {
        ctx.addIssue({
          code: 'custom',
          path: ['supabaseUrl'],
          message: 'Supply a valid Supabase origin',
        })
      }
    }
  })

export function parseRuntimeConfig(input: unknown) {
  const result = runtimeSchema.safeParse(input)
  if (!result.success) {
    const fields = [
      ...new Set(result.error.issues.map((issue) => issue.path.join('.'))),
    ]
    throw new Error(`Invalid runtime configuration (${fields.join(', ')})`)
  }
  return result.data
}
