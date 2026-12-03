import { describe, expect, it } from 'vitest'
import { portalFileMatches } from '../../server/modules/portal/files'
import { portalCommand, signingResult } from '../../shared/validation/portal'

const id = 'bf120000-0000-4000-8000-000000000001'
describe('customer portal input', () => {
  it('requires content bytes that match the declared upload type', () => {
    expect(portalFileMatches('application/pdf', Buffer.from('%PDF-1.4'))).toBe(
      true,
    )
    expect(portalFileMatches('application/pdf', Buffer.from('<script>'))).toBe(
      false,
    )
    expect(portalFileMatches('text/html', Buffer.from('%PDF-1.4'))).toBe(false)
  })
  it('requires affirmative consent and a strong provider digest', () => {
    expect(portalCommand.safeParse({ action: 'sign', id }).success).toBe(false)
    expect(
      portalCommand.safeParse({ action: 'sign', id, consent: true }).success,
    ).toBe(true)
    expect(
      signingResult.safeParse({ id, digest: 'invalid', evidence: 'proof-1' })
        .success,
    ).toBe(false)
    expect(
      signingResult.safeParse({
        id,
        digest: 'a'.repeat(64),
        evidence: 'proof-1',
      }).success,
    ).toBe(true)
  })
})
