# Implementation progress

## Phase 0

- Application shell, design tokens and reusable UI components.
- Environment templates, runtime validation, Supabase client and session utilities.
- Versioned API conventions, liveness and database readiness, and sanitized operational errors.
- PostgreSQL readiness migration and private Storage baseline.
- Linting, formatting, type checks, Vitest, Playwright and CI configuration.
- Documentation for architecture, schema, permissions, decisions and implementation rules.

Verified locally with a production build, linting, formatting, type checking, seven Vitest tests and four Playwright tests in Edge with Supabase disconnected. The built server also rejected incomplete staging configuration at startup.

Live database verification is pending. The Windows development host has no Docker or Podman runtime and no Supabase project was supplied. CI is configured to start local Supabase and exercise the readiness RPC through the built application.

The npm audit still reports advisories in transitive framework tooling. Compatible updates were applied. The audit's remaining framework fix proposes downgrading Nuxt.

## Phase 1

- Invitation-only staff onboarding, login, password recovery, profile changes, and local or global logout.
- Ten seeded departments, configurable heads and reporting lines, scoped RBAC, and database RLS.
- Versioned sequential approvals, staff tasks and comments, notifications, and transactional audit history.
- Permission-aware workspace with dedicated views for core operations.
- PostgreSQL rollback tests for access scope and workflow invariants, and a live Supabase and Mailpit acceptance test in CI.

Verified locally with a production build, linting, formatting, type checking, seven Vitest tests, six Playwright tests in Edge, and the PostgreSQL rollback suite in an embedded PostgreSQL runtime. The SQL checks cover invitation reservation and claim, department setup, reporting cycles, scoped roles, approval order and replay, task assignment, notification ownership, deactivation, and audit write protection.

Live Supabase acceptance is pending. The host has no Docker or Podman runtime. A read-only check of the project configured in the environment template failed at DNS resolution. The local browser run skipped the live invitation and recovery acceptance test. CI is configured to run it with a disposable Supabase and Mailpit stack.

## Phase 2

- Added the provisional project portfolio, property types, units, availability totals, private media, and scoped history.
- Added transactional inventory transitions, reservation cancellation and expiry, and duplicate reservation and allocation constraints.
- Added database and browser verification for portfolio and inventory behavior.

Verified the production build, linting, formatting, type checking, seven Vitest tests, and seven Playwright tests. Both SQL suites passed in an embedded PostgreSQL runtime, including scoped reads, duplicate reservation and allocation constraints, inactive projects, expiry, pricing history, and private file policies.

Live Supabase API and Storage acceptance remain pending because Docker and Podman are unavailable on this host. CI includes simultaneous reservation requests and a private upload, finalization, and download.

Construction progress remains scheduled for Phase 8.

## Phase 3

- Added scoped lead records, CSV import, duplicate detection, merging, assignment, activity history, and table and Kanban views.
- Added inspection booking and outcomes, existing task and notification integration, qualification criteria, and existing workflow approvals.
- Added customer conversion, unit associations, and scoped dashboard metrics and forecasts.

The production build, type checking, linting, formatting, 13 Vitest tests, and eight Playwright tests passed. All three SQL suites passed in embedded PostgreSQL. The sales suite covered lead registration through conversion, normalized duplicates, atomic import rollback, merged history, timed reminders, scoped access, and approval and Payment guards.

Live hosted Supabase acceptance remains pending. The live suite was skipped locally because Docker and Podman are unavailable. CI includes the sales SQL checks and authenticated API checks for registration, assigned visibility, and transition guards.

## Phase 4

- Added approved property purchases, configurable schedules, invoices, PDF previews and downloads, and private payment evidence.
- Added idempotent payment recording and verification, refunds and reversals, receipts and reminders, Sales synchronization, and authorized customer and property summaries.
- Added PostgreSQL balance verification and Finance browser and PDF tests.

Verified the production build, type checking, linting, formatting, 15 unit tests, and nine browser tests. All four SQL suites passed in embedded PostgreSQL. Finance checks covered full and partial payments, installments, duplicates, rejection, overpayments, refunds, reversals, stale adjustment rejection, and unchanged contract prices after asking-price edits. Invoice and receipt routes also generated readable PDFs from an isolated production build using a local Supabase API fixture.

Live Supabase acceptance remains pending. The local live test was skipped because Docker and Podman are unavailable. CI includes the Finance SQL suite against the migrated test database. Hosted deployments use the four Phase 4 migrations in filename order.

## Phase 5

- Added the Administration client portfolio, scoped KYC replacement and review, template publishing, immutable generated documents, approvals, PDFs, and archiving.
- Added scoped allocation rules, approval-backed inventory allocation, administrative handover, and the Administration dashboard.
- Added the full MVP rollback verification suite and a staging readiness and access smoke command.

### MVP acceptance results

On 3 December 2026, all 21 migrations replayed in embedded PostgreSQL and all seven database suites passed. The rollback-only MVP case registered and qualified a lead, converted it to a customer, approved and issued the offer, activated the purchase, independently verified a payment, generated a receipt, and approved the allocation. The Sales stage and inventory status synchronized, one active allocation existed, and the remaining balance stayed at 734.56 after a 500.00 payment on a 1,234.56 purchase.

Security checks covered unauthorized stage changes and allocation, early document issuance, edits to an issued document, KYC self-verification, private KYC reads, and Finance visibility. Finance regression checks covered duplicates, installments, rejection, and controlled reversals. The standalone production build returned the issued PDF and denied draft and anonymous downloads against a controlled Supabase API fixture.

The build, lint, type checking, 17 unit tests, and 12 browser tests passed. The browser test requiring a live Supabase stack and test mailboxes was skipped. Browser fixtures and embedded PostgreSQL verify different layers of the MVP. Hosted Auth, Storage, email delivery, and stakeholder sign-off remain pending.

The [staging runbook](staging.md), environment template, and read-only smoke command are ready. A dedicated staging Supabase project and HTTPS app deployment are still needed, along with company-approved templates, allocation rules, and test mailboxes.

## Phase 6 preflight

- Reviewed the reported inspection outcome and staff invitation failures. The inspection fix explains when an outcome can be recorded and distinguishes an early attempt from a changed booking. The database regression covers both the blocked early attempt and successful completion when due.
- The invitation fix exposes actionable email delivery errors. A verified sending domain and a successful hosted test invitation are still needed to close the reported delivery issue.
- Replayed all 21 migrations and passed all seven PostgreSQL suites, including the Sales, Finance, and Administration handoffs. The hosted readiness endpoint responded successfully.
- The existing versioned workflow engine and Administration document engine are the integration points for Phase 6. Company-approved authority rules, agreement templates, and Legal's signature requirements remain configuration and acceptance inputs.

## Phase 6 implementation in progress

- Advanced the shared approval engine with all-required parallel reviewers, per-step deadlines, decision comments, and audited reassignment. Existing workflows retain their published versions.
- Added legal agreement templates, revision links, stored content digests, and pending legal review and overdue approval counts in Administration.
- Database regression cases cover parallel votes, stale revisions, reassignment, comments, legal revision links, hash verification, and the existing Sales, Finance, and Administration handoffs.
- Outstanding work includes Delegation of Authority matching and financial thresholds, temporary delegation, escalation, document expiry and additional access classification, and signing with evidence tied to the exact issued artifact. A text digest alone cannot serve as signing evidence.

## Phase 7

- Added the Client Relations workspace on existing Sales customers, with officer assignment, scoped communications and internal notes, property associations, and existing Finance balances.
- Added complaint and request registration, assignment, task notifications, status history, resolution, closure, and reopening. Rules match priority, category, department, and deadline. Manual escalation can start a published workflow. The deadline job sends deduplicated supervisor notifications.
- Added questionnaires and staff-recorded responses, existing repository document attachments, and dashboard metrics.
- The rollback test covers the full complaint path, including manual workflow escalation, duplicate suppression for an overdue notification, restricted internal notes, resolution history after reopening, and satisfaction reporting.
- All eight embedded PostgreSQL suites, 17 unit tests, and 13 browser tests passed. One browser test requiring live Supabase and test mailboxes was skipped.
- Hosted verification remains pending. Enable Supabase Cron and confirm delivery with scoped test accounts before live use. Attachments reference existing issued or archived documents. Survey recording is staff-assisted.

## Phase 8

- Added construction plans, project stages, weighted milestones, dependency controls, and approved progress history at project, stage, building, and unit level.
- Added daily and weekly reports, weekly PDF export, site defects and repair evidence, and approved project updates linked to active purchases. All review flows use the existing approval inbox.
- Extended the project file repository with private resumable uploads, version links, and validation. The construction bucket accepts PDF and supported image files up to 50 MiB, subject to the hosted project limit.
- Extended Administration handovers with a company-configured readiness policy, independent approval, filed acknowledgment, and transactional inventory completion. Tests verify that handover leaves the Finance balance unchanged.
- The database tests cover weighted progress, dependency cycles, approval, repair closure, private file revision finalization, and authorized handover. Hosted resumable transfer and stakeholder acceptance remain pending.

## Phase 9

- Part A added the employee database, onboarding, leave, disciplinary cases, exit, and company policies. The Part A database tests passed before work began on Part B.
- Part B added probation, configured attendance, performance reviews, employee and department KPI evaluations, training, and the HR dashboard. The combined HR suite verifies review outcomes, employee feedback confidentiality, attendance scopes, and an expiry reminder.
- The HR lifecycle tests verify employees without logins, policy acknowledgment, document-backed onboarding, scoped confidentiality, leave reservation and overlap rules, and account deactivation with an existing session.
- The build, type checking, lint, 10 PostgreSQL suites, 17 unit tests, and 14 Playwright tests passed. The browser test requiring live Supabase and test mailboxes was skipped.
- Payroll integration is pending Hall 7's provider and approved integration details. Hosted HR acceptance remains pending and requires company-approved entitlements, workflows, templates, and attendance methods.

## Phase 10

- Added an executive report, eight departmental reports, a personal work dashboard, and configurable KPI targets with audited changes.
- Added comparison periods, scoped filters, report freshness, and authorized PDF, CSV and Excel downloads driven by the same reporting query.
- Extended the Finance database regression to reconcile contracted values, collections after refunds and reversals, current balances, transaction statuses, Sales conversion and unit counts. It also checks report grants, cross-module access and KPI evaluation.
- All ten embedded PostgreSQL suites, 22 unit tests, and 16 browser tests passed. The browser suite skipped the staff invitation test that requires live Supabase and test mailboxes.
- In the embedded PostgreSQL benchmark with 5,000 synthetic leads and 2,000 tasks, five runs of a month-long executive report took 358–572 ms. A one-day project report took 18–47 ms. These measurements cover database execution and synthetic data.
- Hosted stakeholder reconciliation remains pending. Apply the Phase 10 migration to staging and compare the report against the source dashboards with the same permissions and date basis. Run performance checks with representative staged record volumes.

## Phase 11

- Added durable integration jobs, retry and webhook deduplication, signed intake, consent, redacted administrative history, and worker health.
- Connected approved sources and adapters for business email, WhatsApp Cloud, Meta Lead Ads and Google Calendar. Existing operational records and reminders provide the automation inputs.
- Passed 11 embedded PostgreSQL suites, 26 unit tests and 17 Playwright tests. The live Supabase invitation test was skipped. Provider delivery, retry and cancellation were verified with simulated provider responses.
- Pending live acceptance includes company credentials, approved templates and recipient consent, scheduler activation and actual delivery checks. Signing notices can accept a signed event for an issued legal agreement from an approved signing provider. Accounting and payroll remain dependent on confirmed interfaces.

## Phase 12

- Added invitation-based customer access, purchases and verified Finance views, issued document release, private uploads, support tickets and feedback, and project updates.
- Added portal consent and a signed provider completion callback for agreement versions. Hosted signing requires Hall 7's approved provider and relay.
- Added mobile staff shortcuts and camera capture in the existing construction file upload workflow. The portal does not cache sensitive data for offline use.
- Passed 12 embedded PostgreSQL suites, 28 unit tests, and 19 Playwright tests. Two independent customer sessions were tested for isolation. The live Supabase invitation test was skipped.
- Verify real invitations, password recovery, storage transfer and the signing provider in staging using two independent customer accounts. [Phase 12 acceptance guide](client-portal.md)
