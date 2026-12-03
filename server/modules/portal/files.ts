import { getHeader, getRequestWebStream, type H3Event } from 'h3'
import { ApiError } from '../../core/api'

const limit = 4 * 1024 * 1024
const formats = {
  'application/pdf': Buffer.from('%PDF-'),
  'image/png': Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
  'image/jpeg': Buffer.from([255, 216, 255]),
}
export function portalFileMatches(mime: string, bytes: Uint8Array) {
  const prefix = formats[mime as keyof typeof formats]
  return !!prefix && prefix.every((byte, index) => bytes[index] === byte)
}
export async function readPortalFile(event: H3Event) {
  const type = getHeader(event, 'content-type') ?? ''
  if (
    !Object.hasOwn(formats, type) ||
    Number(getHeader(event, 'content-length')) > limit
  )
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
      if (size > limit) {
        await reader.cancel()
        throw new ApiError('INVALID_INPUT')
      }
      chunks.push(value)
    }
  } finally {
    reader.releaseLock()
  }
  const bytes = Buffer.concat(chunks, size)
  if (!portalFileMatches(type, bytes)) throw new ApiError('INVALID_INPUT')
  return { bytes, type }
}
