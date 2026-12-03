import { createHmac } from 'node:crypto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  checkIntake,
  checkResend,
} from '../../server/modules/integrations/security'
import {
  calendarId,
  sendEmail,
  sendWhatsApp,
  syncCalendar,
} from '../../server/modules/integrations/providers'

afterEach(() => {
  vi.unstubAllEnvs()
  vi.unstubAllGlobals()
})
describe('provider adapters and webhook signatures', () => {
  it('verifies signed intake bytes and rejects stale or altered requests', () => {
    const body = '{"eventId":"submission-123"}'
    const timestamp = String(Math.floor(Date.now() / 1000))
    const sign = (time: string) =>
      createHmac('sha256', 'secret')
        .update(time + '.' + body)
        .digest('hex')
    expect(checkIntake('secret', timestamp, body, sign(timestamp))).toBe(true)
    expect(checkIntake('secret', timestamp, body + ' ', sign(timestamp))).toBe(
      false,
    )
    expect(checkIntake('secret', '1000000000', body, sign('1000000000'))).toBe(
      false,
    )
    const digest = createHmac('sha256', 'secret')
      .update('signed_id.' + timestamp + '.' + body)
      .digest('base64')
    const secret = 'whsec_' + Buffer.from('secret').toString('base64')
    expect(
      checkResend(secret, 'signed_id', timestamp, body, 'v1,' + digest),
    ).toBe(true)
    expect(
      checkResend(secret, 'another_id', timestamp, body, 'v1,' + digest),
    ).toBe(false)
  })
  it('sends through Resend with a stable idempotency key and classifies a rate limit', async () => {
    vi.stubEnv('HALL7_RESEND_KEY', 'test-key')
    vi.stubEnv('HALL7_RESEND_FROM', 'sender@example.test')
    const fetch = vi
      .fn()
      .mockResolvedValueOnce(new Response('', { status: 429 }))
      .mockResolvedValueOnce(Response.json({ id: 'provider-reference' }))
    vi.stubGlobal('fetch', fetch)
    const message = {
      contact: 'receiver@example.test',
      subject: 'Test',
      template: 'Notice',
    }
    await expect(sendEmail('persistent-job', message)).rejects.toMatchObject({
      code: 'provider_429',
      retryable: true,
    })
    await expect(sendEmail('persistent-job', message)).resolves.toBe(
      'provider-reference',
    )
    expect(
      fetch.mock.calls.map((call) => call[1].headers['idempotency-key']),
    ).toEqual(['persistent-job', 'persistent-job'])
  })
  it('holds WhatsApp jobs for reconciliation when the outcome is uncertain', async () => {
    vi.stubEnv('HALL7_WHATSAPP_TOKEN', 'test-key')
    vi.stubEnv('HALL7_WHATSAPP_PHONE_ID', '1234')
    vi.stubEnv('HALL7_WHATSAPP_API_VERSION', 'v24.0')
    vi.stubEnv('HALL7_WHATSAPP_LANGUAGE', 'en')
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(new Response('', { status: 503 })),
    )
    await expect(
      sendWhatsApp({ contact: '234123456789', template: 'test_notice' }),
    ).rejects.toMatchObject({ code: 'outcome_unknown', retryable: false })
  })
  it('uses one deterministic Google Calendar ID across create, update and cancellation', async () => {
    for (const key of [
      'CLIENT_ID',
      'CLIENT_SECRET',
      'REFRESH_TOKEN',
      'CALENDAR_ID',
    ])
      vi.stubEnv('HALL7_GOOGLE_' + key, 'test')
    const fetch = vi.fn()
    for (const [method, status] of [
      ['PATCH', 404],
      ['PATCH', 200],
      ['DELETE', 404],
    ] as const) {
      fetch.mockResolvedValueOnce(Response.json({ access_token: 'test' }))
      fetch.mockResolvedValueOnce(new Response('', { status }))
      if (method === 'PATCH' && status === 404)
        fetch.mockResolvedValueOnce(Response.json({ id: 'calendar' }))
    }
    vi.stubGlobal('fetch', fetch)
    const event = {
      group: 'inspection',
      recordId: '123',
      title: 'Inspection',
      start: '2026-12-03T15:00:00Z',
      end: '2026-12-03T16:00:00Z',
      cancel: false,
    }
    const id = calendarId(event)
    await expect(syncCalendar(event)).resolves.toBe(id)
    await expect(
      syncCalendar({ ...event, start: '2026-12-03T15:30:00Z' }),
    ).resolves.toBe(id)
    await expect(syncCalendar({ ...event, cancel: true })).resolves.toBe(id)
    expect(
      fetch.mock.calls
        .filter(
          (call) => call[1].method === 'PATCH' || call[1].method === 'DELETE',
        )
        .every((call) => call[0].endsWith('/' + id)),
    ).toBe(true)
  })
})
