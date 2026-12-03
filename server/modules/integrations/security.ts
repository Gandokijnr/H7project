import { createHmac, timingSafeEqual } from 'node:crypto'

export function equalSecret(left: string, right: string) {
  const a = Buffer.from(left)
  const b = Buffer.from(right)
  return a.length === b.length && timingSafeEqual(a, b)
}

export function checkMeta(secret: string, body: string, signature: string) {
  return (
    !!secret &&
    equalSecret(
      signature,
      'sha256=' + createHmac('sha256', secret).update(body).digest('hex'),
    )
  )
}

export function freshTimestamp(value: string, now = Date.now()) {
  return /^\d{10}$/.test(value) && Math.abs(now / 1000 - Number(value)) <= 300
}

export function checkIntake(
  secret: string,
  timestamp: string,
  body: string,
  signature: string,
) {
  return (
    !!secret &&
    freshTimestamp(timestamp) &&
    equalSecret(
      signature,
      createHmac('sha256', secret)
        .update(timestamp + '.' + body)
        .digest('hex'),
    )
  )
}

export function checkResend(
  secret: string,
  id: string,
  timestamp: string,
  body: string,
  signatures: string,
) {
  if (!secret.startsWith('whsec_') || !id || !freshTimestamp(timestamp))
    return false
  const expected = createHmac('sha256', Buffer.from(secret.slice(6), 'base64'))
    .update(id + '.' + timestamp + '.' + body)
    .digest('base64')
  return signatures
    .split(' ')
    .some((item) => equalSecret(item, 'v1,' + expected))
}
