import type { z } from 'zod'
import { readBody, type H3Event } from 'h3'
import { ApiError } from './api'

export function validateInput<Schema extends z.ZodType>(
  schema: Schema,
  value: unknown,
): z.output<Schema> {
  const result = schema.safeParse(value)
  if (!result.success) throw new ApiError('INVALID_INPUT')
  return result.data
}

export async function readInput<Schema extends z.ZodType>(
  event: H3Event,
  schema: Schema,
) {
  const body: unknown = await readBody(event, { strict: true }).catch(() => {
    throw new ApiError('INVALID_INPUT')
  })
  return validateInput(schema, body)
}
