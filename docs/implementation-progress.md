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

Hosted staging is pending provisioning and company-approved templates and rules. Follow the [staging runbook](staging.md) for stakeholder acceptance.
