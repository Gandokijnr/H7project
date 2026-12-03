# Phase 11 integrations

Apply `20261203150000_integrations.sql` after Phase 10. Configure a staging worker and use company-approved provider accounts and recipient test data. New rules start disabled. System Administrators can find them under **Integrations**.

## Server configuration

Set these variables in the deployment's secret manager. Keep per-source intake secrets distinct and generate the worker bearer secret independently. The application shows whether required credentials are present and reports the last worker scan and actual job outcomes.

| Capability              | Server configuration                                                                                                                                                                         |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Worker                  | `HALL7_INTEGRATION_WORKER_SECRET`                                                                                                                                                            |
| Resend API              | `HALL7_RESEND_KEY`, `HALL7_RESEND_FROM`, `HALL7_RESEND_WEBHOOK_SECRET`                                                                                                                       |
| WhatsApp Cloud          | `HALL7_WHATSAPP_TOKEN`, `HALL7_WHATSAPP_PHONE_ID`, `HALL7_WHATSAPP_API_VERSION`, `HALL7_WHATSAPP_LANGUAGE`                                                                                   |
| Meta callbacks          | `HALL7_META_APP_SECRET`, `HALL7_META_VERIFY_TOKEN`, `HALL7_META_PAGE_ID`                                                                                                                     |
| Meta Lead Ads retrieval | `HALL7_META_LEADS_TOKEN`, `HALL7_META_API_VERSION`                                                                                                                                           |
| Google Calendar         | `HALL7_GOOGLE_CLIENT_ID`, `HALL7_GOOGLE_CLIENT_SECRET`, `HALL7_GOOGLE_REFRESH_TOKEN`, `HALL7_GOOGLE_CALENDAR_ID`                                                                             |
| Signed intake           | `HALL7_INTAKE_WEBSITE_SECRET`, `HALL7_INTAKE_META_ADS_SECRET`, `HALL7_INTAKE_WHATSAPP_SECRET`, `HALL7_INTAKE_EVENTS_SECRET`, `HALL7_INTAKE_OPERATIONS_SECRET`, `HALL7_INTAKE_SIGNING_SECRET` |

Staff invitations continue through Supabase Auth with custom Resend SMTP. Verify their delivery in Resend's SMTP activity. Register `POST /api/v1/integrations/webhooks/resend` for sent, delivered, delayed, bounced, complained and failed events. [Resend webhook verification](https://resend.com/changelog/managing-webhooks-via-api)

Subscribe the approved Meta app to the configured Page's lead events and the approved WhatsApp account's messages. Set the callback URL to `/api/v1/integrations/webhooks/meta`. Use an approved Page token and permissions for lead retrieval. Standard Lead Ads forms should provide a name plus email or phone. WhatsApp captures sender names and phone numbers from incoming text inquiries and tracks provider message status. Enable separate lead source and outbound notification rules. [WhatsApp Business Platform](https://developers.facebook.com/documentation/business-messaging/whatsapp/overview)

Grant the integration account access to a dedicated private Google Calendar. ERP inspections, construction milestones and handover dates enqueue calendar changes when their rules are enabled. Inspections without an explicit end use one hour. Date-only milestones and handovers use Lagos day boundaries. The signed operations intake supports staff or customer meetings and authorized HR calendar events with explicit time bounds. Use neutral summaries. [Google Calendar event IDs](https://developers.google.com/workspace/calendar/api/guides/create-events)

## Worker schedule

Schedule HTTPS GET requests to `/api/v1/integrations/worker` from the company scheduler. Supply the worker secret in the `Authorization: Bearer …` header. Set the execution cadence based on approved delivery latency and volume. Each call scans enabled reminder sources and works a batch of up to five jobs. An environment can run multiple workers. PostgreSQL coordinates job leases and calendars serialize updates for the same record. Supabase Cron with a Vault-backed HTTP request or the deployment's scheduler can invoke the endpoint. Store the secret in the scheduler's credential store.

Existing notification rows supply approvals, inspection reminders, finance reminders, complaint escalations, probation and training notices. The worker also schedules follow-up, overdue approval, and construction milestone and reporting reminders from current records. Daily repeats use the Lagos date. Payment reminders check the outstanding installment at send time. Enable customer email and WhatsApp only with recorded consent. WhatsApp templates must already be approved for the configured locale. Use generic notices pointing users to approved channels for protected documents.

## Scoped external API

`POST /api/v1/integrations/intake/{source}` accepts `website`, `meta_ads`, `whatsapp`, `events`, `operations` or `signing`. Only enable sources approved for the deployment. Keep signing on the sending server. Supply the current Unix seconds in `X-Hall7-Timestamp` and lowercase hex HMAC-SHA256 over `timestamp.rawJson` in `X-Hall7-Signature`. Sign the original body bytes. A signed intake credential authorizes one source. Use a stable event ID across retries. Responses report `accepted` or `duplicate`. Credentials, validation, and source rate limits produce 401, 400 and 429 as appropriate.

Lead payload example:

```json
{
  "eventId": "website-form-123",
  "name": "Test Lead",
  "email": "lead@example.test"
}
```

Calendar operations require a stable ERP record UUID, a group of `meeting`, `milestone`, `handover` or `hr_event`, ordered updates from the source, and RFC 3339 start/end timestamps. Reuse the record UUID to update or cancel the same event, and give each update a unique event ID.

```json
{
  "eventId": "meeting-123-created",
  "recordId": "bf000000-0000-4000-8000-000000000001",
  "group": "meeting",
  "title": "Customer meeting",
  "start": "2026-12-03T11:00:00+01:00",
  "end": "2026-12-03T12:00:00+01:00",
  "cancel": false
}
```

## Staging acceptance

An approved signing system can POST `eventId` and `documentId` to the signing source after it opens a signing request for an issued legal agreement. The ERP resolves the recipient and sends a generic consent-controlled email. Keep signature execution, access links and evidence in the approved signing system. An agreement that is missing or unissued returns `ineligible`.

1. Verify provider credentials with synthetic accounts and enable one rule per channel. Run the worker twice and check timestamps and provider histories.
2. Submit the same signed lead event twice, then submit another event with the same normalized contact. Confirm one CRM lead and a single assignment notification. Test a modified body, stale timestamp, wrong source secret and unauthorized staff access.
3. Record consent for an approved test destination. Schedule and reschedule an inspection. Verify one calendar object and confirm old pending reminders become ineligible. Cancel it and confirm the calendar event is removed. Revoke consent before a queued notice runs and confirm delivery is suppressed.
4. Simulate a 429 and a provider timeout. Check delayed retries, fixed email idempotency keys, and manual review for unknown WhatsApp outcomes. Replay a signed delivery event and confirm the outcome stays consistent.
5. Test an invitation via Auth and verify live email, WhatsApp delivery and calendar permissions. Confirm private documents stay in controlled storage. Check job administration from an ordinary staff account.
6. Obtain approval before enabling live destinations. Document signing delivery requires an approved signing workflow that produces authoritative signing requests. Payroll and accounting connections depend on Hall 7 supplying provider requirements and interfaces.
