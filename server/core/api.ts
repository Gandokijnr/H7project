import {
  defineEventHandler,
  setResponseHeader,
  setResponseStatus,
  type H3Event,
} from 'h3'
import type { ApiFailure, ApiSuccess } from '../../shared/contracts/api'

const errors = {
  INVALID_INPUT: { status: 400, message: 'Invalid request input.' },
  UNAUTHENTICATED: { status: 401, message: 'Authentication is required.' },
  FORBIDDEN: { status: 403, message: 'Access is denied.' },
  RATE_LIMITED: {
    status: 429,
    message: 'Too many requests. Try again shortly.',
  },
  NOT_FOUND: { status: 404, message: 'Resource was not found.' },
  DUPLICATE_LEAD: {
    status: 409,
    message:
      'A lead with this phone or email already exists. Contact a sales manager to review it.',
  },
  CONFLICT: {
    status: 409,
    message: 'The operation conflicts with the current state.',
  },
  INSPECTION_NOT_DUE: {
    status: 409,
    message:
      'Record the outcome once the inspection’s scheduled time has arrived.',
  },
  INSPECTION_STATE_CHANGED: {
    status: 409,
    message:
      'This inspection or its lead has changed. Reopen the lead and check the current booking before recording an outcome.',
  },
  BOOTSTRAP_NOT_READY: {
    status: 503,
    message:
      'Administrator setup is not ready. Apply the pending Hall 7 ERP database migrations, then try again.',
  },
  INVITATION_SMTP_REQUIRED: {
    status: 503,
    message:
      'This address cannot receive invitations from the default email service. Configure custom SMTP in Supabase Auth, then retry.',
  },
  INVITATION_RATE_LIMITED: {
    status: 429,
    message:
      'The invitation email limit has been reached. Wait before sending another invitation.',
  },
  INVITATION_DELIVERY_FAILED: {
    status: 503,
    message:
      'The invitation email could not be sent. Check the Supabase Auth logs and email delivery settings, then retry.',
  },
  UNAVAILABLE: { status: 503, message: 'A required service is unavailable.' },
  INTERNAL_ERROR: { status: 500, message: 'An unexpected error occurred.' },
} as const

export class ApiError extends Error {
  constructor(readonly code: keyof typeof errors) {
    super(errors[code].message)
  }
}

export function apiHandler<T>(
  operation: string,
  handler: (event: H3Event) => T | Promise<T>,
) {
  return defineEventHandler(
    async (event): Promise<ApiSuccess<T> | ApiFailure> => {
      const requestId = crypto.randomUUID()
      setResponseHeader(event, 'x-request-id', requestId)
      try {
        return { data: await handler(event), requestId }
      } catch (cause) {
        const code = cause instanceof ApiError ? cause.code : 'INTERNAL_ERROR'
        const { status, message } = errors[code]
        setResponseStatus(event, status)
        if (status >= 500) {
          console.error(
            JSON.stringify({
              level: 'error',
              operation,
              status,
              code,
              requestId,
            }),
          )
        }
        return { error: { code, message }, requestId }
      }
    },
  )
}
