import { getHeader, getRequestWebStream, type H3Event } from 'h3'
import { ApiError } from '../../core/api'

export async function boundedIntegrationBody(event: H3Event) {
  if (Number(getHeader(event, 'content-length')) > 65536)
    throw new ApiError('INVALID_INPUT')
  const reader = getRequestWebStream(event)?.getReader()
  if (!reader) throw new ApiError('INVALID_INPUT')
  const chunks: Uint8Array[] = []
  let size = 0
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      size += value.byteLength
      if (size > 65536) {
        await reader.cancel()
        throw new ApiError('INVALID_INPUT')
      }
      chunks.push(value)
    }
  } finally {
    reader.releaseLock()
  }
  if (!size) throw new ApiError('INVALID_INPUT')
  return Buffer.concat(chunks, size).toString('utf8')
}
export function integrationJson(body: string): unknown {
  try {
    return JSON.parse(body)
  } catch {
    throw new ApiError('INVALID_INPUT')
  }
}
