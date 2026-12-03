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
  AUTH_ACCOUNT_EXISTS: {
    status: 409,
    message:
      'An Auth account already exists for this email. Use the existing account and run the administrator bootstrap SQL to grant its role.',
  },
  BOOTSTRAP_NOT_READY: {
    status: 503,
    message:
      'Administrator setup is not ready. Apply the pending Hall 7 ERP database migrations, then try again.',
  },
  BOOTSTRAP_CLEANUP_FAILED: {
    status: 503,
    message:
      'Administrator setup failed and its temporary Auth account could not be removed. Contact an operator before retrying.',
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
