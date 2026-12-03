# Architecture

Hall 7 ERP is a Nuxt 4 modular monolith deployed as one Nitro Node server. Supabase provides one PostgreSQL database, managed Auth, and private Storage per environment.

```text
app/pages/                    Route adapters, sign-in, and system status
app/layouts/                  Public and staff shells
app/components/ui/            Shared primitives
app/features/auth/            Supabase browser session and Pinia staff context
app/features/core/            Staff, organization, workflow, task, and system views
server/api/v1/                Health, Auth, and whitelisted core route adapters
server/core/                  Configuration, API responses, validation, and Supabase
server/modules/core/          Staff context, scoped reads, and database error mapping
shared/                       Serializable contracts and Zod schemas
supabase/migrations/          Ordered PostgreSQL migrations
tests/                        Unit, browser, and PostgreSQL verification
```

Supabase Auth stores the browser session per tab. The app sends bearer tokens to Nitro, which verifies identity and resolves staff context. User-scoped requests retain the actor identity for RLS. A server-only client uses the secret key to send invitations. The email templates place one-time tokens in the fragment, which the browser clears before verifying with Auth.

Reads use `GET /api/v1/core/<resource>` with bounded pagination and parent filters for history, steps, and comments. Writes use `POST /api/v1/core/commands/<action>`. Nitro accepts registered actions, validates with Zod, and authorizes against the resource. Database commands repeat authorization and validate transitions within the write transaction. Navigation uses a permission summary. API access also depends on the record scope.

Use `apiHandler` with a static operation name. Success uses `{ data, requestId }`. Failures use `{ error: { code, message }, requestId }` with the HTTP status. Operational logs omit tokens, payloads, raw exceptions, connection details, and personal information. Business audit events use separate access-controlled storage.

Add future modules under `app/features/<module>` and `server/modules/<module>`. Keep route adapters thin and integrate through the owning service. Resolve access from trusted database relationships. Register workflow and task references through an authorized surface. Commit business mutations and audit events together.

## Project inventory

Phase 2 owns its UI and data access under `app/features/inventory` and `server/modules/inventory`. The `/api/v1/inventory` routes reuse staff identity, the standard API envelope, validated commands, and existing grant evaluation. PostgreSQL repeats authorization and locks the project during inventory changes.

Project and unit creation register the reusable references consumed by workflow and task commands. Inventory history reads scoped entries from the central audit table. File uploads use the staff user's existing Supabase session and private Storage.

## Marketing and Sales CRM

The CRM uses `app/features/sales` and `/api/v1/sales`. Nitro validates individual commands and parses CSV imports. PostgreSQL repeats permission checks and commits each command and its history together. Sales dashboard aggregates execute against staff-scoped RLS reads.

Lead references integrate the CRM with existing workflows, tasks, audit events, and notifications. Inspections create or update the existing task and a timed in-app notification. Qualifying leads can request a configured approval workflow against an inventory unit. Customer conversion and property associations do not mutate inventory or payments.

## Property finance

The `/api/v1/finance` routes use the existing staff identity, API envelope, workflow engine, audit trail, and private Storage. Contract approvals and payment approvals attach to a purchase reference. Authorized commands lock the purchase while settling payments, writing audit events, issuing receipts, and updating Sales. RLS-scoped PostgreSQL views supply authoritative balances and schedule allocations.

Invoices and receipts carry immutable party and amount snapshots. Nitro renders PDFs using those records and bundled fonts. Evidence is uploaded through the existing private bucket and finalized only after Storage reports the matching object. Customer and unit profiles show the same Finance balance view where the caller has access.

## Administration and document automation

The Administration workspace reads customer and lead information from Sales, property status from Inventory, and purchase balances and documents from Finance. Each source retains its own access checks. KYC evidence uses the existing private Storage bucket with customer-scoped policies that are separate from general portfolio visibility.

Document drafts render the current approved template version with values from the owning records and a reserved sequence number. The stored body and reference remain fixed during review and after issue. The common PDF renderer uses the issued snapshot. Document issuance and allocation approval use the existing workflow engine. Allocation rechecks the locked purchase and project before invoking the inventory allocation transition.

## Advanced workflows and legal revisions

Workflow instances still pin a published version. A step may require all its named approvers in parallel. The existing row lock and revision check serialize each recorded decision. Pending approvers use the existing inbox and notifications. Legal agreements use the Administration template and approval path. Each revision is a separate document with its own reference and a link to the prior version.

## Client Relations

The Client Relations workspace links to the Sales customer and property records. Financial summaries use the existing Finance API, and issued-document attachments use the existing Administration repository and download authorization. Ticket assignments create shared tasks. Manual escalations can start a published workflow, and the deadline job sends scoped in-app notifications with duplicate suppression.

## Construction

Construction extends the existing Projects workspace and uses the shared workflow engine for progress, daily and weekly reports, repairs, updates, and handover. Weighted progress is calculated in PostgreSQL. Files extend the existing project file repository with a private Supabase Storage namespace. The browser transfers resumable chunks directly to Storage and uses short-lived download links.

Handover reuses the Administration handover, inventory allocation, and Finance balance. Finalization locks the authoritative purchase and unit, rechecks eligibility, and invokes the existing inventory transition. Project updates link approved content to active purchases for future delivery channels.

## Human Resources

HR employee records link optionally to staff login accounts. Scoped database commands use the existing workflow engine and private Storage. Employee contacts, disciplinary cases, and exit interviews have independent access policies. Exit completion calls the existing staff-account command so department head cleanup and session invalidation apply.

Probation, performance, KPI, and training use typed review records tied to published templates, shared tasks, and approval history. Attendance records store the configured method, date, outcome, and responsible staff member. Payroll remains an external integration once Hall 7 confirms its provider.

## Phase 10 management reporting

The Nitro API at `GET /api/v1/reporting` validates dates, identifiers, report section and output format. It calls `management_report` with the staff session, so the reporting aggregates execute under the caller’s existing operational RLS policies. Department reports are projections of the same executive dataset. PDF uses the existing document renderer. CSV and Excel use the same numeric strings and reporting rows returned by the database.

`GET /api/v1/reporting/me` reads assigned operational work, the shared approval inbox and authorized employee KPI results. Lists are capped at ten rows per category, with workspace links for the full queues. No operational or report snapshots are cached. Requests read fresh records, and the database supplies a common evaluation timestamp for the management report. Supporting indexes cover report dates and department work. Review query plans with representative production volumes before applying cache or materialized-view strategies.

## Phase 11 integrations

Business transactions queue references to committed operational events in PostgreSQL. A scheduled Nitro worker claims batches with expiring leases and sends through provider adapters after commit. The existing in-app notification rows feed reminders, and external captures reuse the Sales leads, assignment notification and audit infrastructure. Providers never receive direct database access. [Integration setup and API contract](integrations.md)

## Phase 12 customer portal

The portal uses the shared Supabase Auth project with a separate browser session storage key. The server authenticates the session and confirms an active customer association. Database functions return customer-specific projections with fixed columns and authoritative CRM ownership checks. They leave the existing staff RLS policies intact. Customer writes use explicit command functions for Client Relations, payment evidence intake, document consent and staff administration.
