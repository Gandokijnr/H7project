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

Phase 2 awaits instruction.
