import { createHash } from 'node:crypto'
import { leadEvent } from '../../../shared/validation/integrations'

export class ProviderFailure extends Error {
  constructor(
    readonly code: string,
    readonly retryable = false,
  ) {
    super(code)
  }
}
function required(...values: (string | undefined)[]) {
  if (values.some((value) => !value))
    throw new ProviderFailure('not_configured')
}

async function call(url: string, init: RequestInit, timeoutRetry = true) {
  try {
    return await fetch(url, {
      ...init,
      redirect: 'error',
      signal: AbortSignal.timeout(6000),
    })
  } catch {
    throw new ProviderFailure(
      timeoutRetry ? 'network_error' : 'outcome_unknown',
      timeoutRetry,
    )
  }
}
function check(response: Response, idempotent = true) {
  if (!response.ok) {
    if (!idempotent && response.status >= 500)
      throw new ProviderFailure('outcome_unknown')
    throw new ProviderFailure(
      'provider_' + response.status,
      response.status === 429 || response.status >= 500,
    )
  }
}

export async function sendEmail(
  id: string,
  message: { contact: string; subject: string; template: string },
) {
  const { HALL7_RESEND_KEY: key, HALL7_RESEND_FROM: from } = process.env
  required(key, from)
  const response = await call('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      authorization: 'Bearer ' + key,
      'content-type': 'application/json',
      'idempotency-key': id,
    },
    body: JSON.stringify({
      from,
      to: [message.contact],
      subject: message.subject,
      text: message.template,
    }),
  })
  check(response)
  return ((await response.json()) as { id: string }).id
}

export async function sendWhatsApp(message: {
  contact: string
  template: string
}) {
  const {
    HALL7_WHATSAPP_TOKEN: token,
    HALL7_WHATSAPP_PHONE_ID: phone,
    HALL7_WHATSAPP_API_VERSION: version,
    HALL7_WHATSAPP_LANGUAGE: language,
  } = process.env
  required(token, phone, version, language)
  if (!/^v\d+\.\d+$/.test(version!) || !/^\d+$/.test(phone!))
    throw new ProviderFailure('invalid_configuration')
  const response = await call(
    'https://graph.facebook.com/' + version + '/' + phone + '/messages',
    {
      method: 'POST',
      headers: {
        authorization: 'Bearer ' + token,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        messaging_product: 'whatsapp',
        to: message.contact,
        type: 'template',
        template: { name: message.template, language: { code: language } },
      }),
    },
    false,
  )
  check(response, false)
  try {
    const result = (await response.json()) as { messages?: { id: string }[] }
    if (result.messages?.[0]?.id) return result.messages[0].id
  } catch {
    /* The provider may already have accepted the message. */
  }
  throw new ProviderFailure('outcome_unknown')
}

export interface CalendarEvent {
  group: string
  recordId: string
  title: string
  start: string
  end: string
  cancel: boolean
}
export function calendarId(event: Pick<CalendarEvent, 'group' | 'recordId'>) {
  return createHash('sha256')
    .update(event.group + ':' + event.recordId)
    .digest('hex')
}
export async function syncCalendar(event: CalendarEvent) {
  const {
    HALL7_GOOGLE_CLIENT_ID: client,
    HALL7_GOOGLE_CLIENT_SECRET: secret,
    HALL7_GOOGLE_REFRESH_TOKEN: refresh,
    HALL7_GOOGLE_CALENDAR_ID: calendar,
  } = process.env
  required(client, secret, refresh, calendar)
  const token = await call('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({
      client_id: client!,
      client_secret: secret!,
      refresh_token: refresh!,
      grant_type: 'refresh_token',
    }),
  })
  check(token)
  const { access_token } = (await token.json()) as { access_token: string }
  const id = calendarId(event)
  const url =
    'https://www.googleapis.com/calendar/v3/calendars/' +
    encodeURIComponent(calendar!) +
    '/events'
  const headers = {
    authorization: 'Bearer ' + access_token,
    'content-type': 'application/json',
  }
  const body = JSON.stringify({
    id,
    summary: event.title,
    visibility: 'private',
    start: { dateTime: event.start },
    end: { dateTime: event.end },
  })
  if (event.cancel) {
    const result = await call(url + '/' + id, { method: 'DELETE', headers })
    if (![404, 410].includes(result.status)) check(result)
  } else {
    const result = await call(url + '/' + id, {
      method: 'PATCH',
      headers,
      body,
    })
    if (result.status === 404) {
      const inserted = await call(url, { method: 'POST', headers, body })
      if (inserted.status === 409)
        check(await call(url + '/' + id, { method: 'PATCH', headers, body }))
      else check(inserted)
    } else check(result)
  }
  return id
}

export function providerStatus() {
  const e = process.env
  return {
    resend: !!(e.HALL7_RESEND_KEY && e.HALL7_RESEND_FROM),
    whatsapp: !!(
      e.HALL7_WHATSAPP_TOKEN &&
      e.HALL7_WHATSAPP_PHONE_ID &&
      e.HALL7_WHATSAPP_API_VERSION &&
      e.HALL7_WHATSAPP_LANGUAGE
    ),
    googleCalendar: !!(
      e.HALL7_GOOGLE_CLIENT_ID &&
      e.HALL7_GOOGLE_CLIENT_SECRET &&
      e.HALL7_GOOGLE_REFRESH_TOKEN &&
      e.HALL7_GOOGLE_CALENDAR_ID
    ),
    worker: !!e.HALL7_INTEGRATION_WORKER_SECRET,
    metaLeads: !!(
      e.HALL7_META_LEADS_TOKEN &&
      e.HALL7_META_APP_SECRET &&
      e.HALL7_META_VERIFY_TOKEN &&
      e.HALL7_META_API_VERSION
    ),
  }
}

export async function getMetaLead(id: string) {
  const { HALL7_META_LEADS_TOKEN: token, HALL7_META_API_VERSION: version } =
    process.env
  required(token, version)
  if (!/^v\d+\.\d+$/.test(version!) || !/^\d{1,40}$/.test(id))
    throw new ProviderFailure('invalid_configuration')
  const response = await call(
    'https://graph.facebook.com/' + version + '/' + id + '?fields=field_data',
    {
      headers: { authorization: 'Bearer ' + token },
    },
  )
  check(response)
  const raw = (await response.json()) as {
    field_data?: { name: string; values: string[] }[]
  }
  const fields = new Map(
    raw.field_data?.map((field) => [field.name, field.values[0]]),
  )
  const parsed = leadEvent.safeParse({
    eventId: id,
    name:
      fields.get('full_name') ??
      [fields.get('first_name'), fields.get('last_name')]
        .filter(Boolean)
        .join(' '),
    email: fields.get('email') || undefined,
    phone: fields.get('phone_number') || undefined,
  })
  if (!parsed.success) throw new ProviderFailure('invalid_lead_fields')
  return parsed.data
}
