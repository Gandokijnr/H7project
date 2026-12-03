# Decision log

| Phase | Decision                                                          | Rationale                                                                                |
| ----- | ----------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| 0     | Deploy one modular monolith.                                      | Departmental services share a runtime and PostgreSQL transaction boundary.               |
| 0     | Use separate Supabase projects for staging and production.        | Environments have separate identity, storage, credentials, and migration history.        |
| 0     | Separate liveness and readiness.                                  | Operators can distinguish runtime health from database access.                           |
| 0     | Keep ERP Storage private.                                         | Each feature can introduce policies matching its ownership rules.                        |
| 1     | Verify bearer identity and persist browser sessions per tab.      | Sessions survive reloads without persisting beyond the browser tab.                      |
| 1     | Use the server secret key for invitations.                        | Business operations retain the staff member's RLS context.                               |
| 1     | Bootstrap one immutable system administration role.               | Configuration remains recoverable while approval authority requires explicit assignment. |
| 1     | Publish immutable sequential workflow versions.                   | Existing instances retain their steps when definitions change.                           |
| 1     | Write state changes, history, audit, and notices transactionally. | Users see a consistent workflow or task outcome.                                         |
| 1     | Use registered references for project scope.                      | Phase 1 can apply project permissions before a Projects module exists.                   |

## Phase 2

- Use fixed-precision NGN amounts and pass decimal strings through the API.
- Seed proposed developments as unconfirmed records.
- Serialize lifecycle operations by project and use partial unique indexes for active reservations and allocations.
- Provide explicit expiry with optional deadlines while company policy is pending.
- Use the existing workflow reference registry, audit infrastructure, and private bucket.

## Phase 3

- Normalize contact information in PostgreSQL, reject exact collisions, and preserve original lead identifiers on merged activity.
- Reuse the core task, notification, and approval contracts for inspections and offers.
- Separate CRM conversion and property associations from inventory sales and Finance verification.
- Calculate preliminary forecast from configurable stage probabilities and estimated transaction values using scoped database reads.

## Phase 4

- Preserve contract terms and document details as snapshots and represent corrections as explicit audited events.
- Require the existing approval engine for contracts, payments, refunds, and reversals. Separate recording from final verification.
- Allocate net verified collections by due date and show overpayments as credit. Retain the original payment and each approved adjustment.
- Generate numbered documents from immutable approved data and require a reason for voiding or reissuing.
- Use separate purchase and transaction date dimensions for dashboard filters.

## Phase 5

- Extend the owning customer record for address and capture quoted offer terms on the Sales offer. Reuse source records throughout the portfolio.
- Publish company-supplied plain-text templates with an explicit placeholder list, numbering format, workflow version, and signatory. Freeze content before approval and issue the same version.
- Use one transaction-safe counter per prefix and rendered year segment. Include the year segment in the unique reference when configured.
- Enforce KYC file scope independently of general portfolio access and preserve every uploaded replacement and review.
- Require configured project allocation rules rather than assuming a payment threshold. Reuse the existing inventory allocation record and enforce present eligibility on completion.

## Phase 6 increments

- Use all-required approval within a parallel step. Keep the existing workflow row lock and optimistic revision so two decisions cannot advance the same revision.
- Represent a legal revision as a new workflow-reviewed document linked to its predecessor. Digest stored text for comparison metadata and retain issued versions.

## Phase 7

- Extend the Sales customer record through a separate officer association. Keep assignments, communications, complaints, and surveys in Client Relations.
- Link existing issued repository documents and reuse their download authorization. Record staff-assisted survey results and retain the published prompts referenced by each result.
- Schedule overdue notifications in PostgreSQL and keep manual escalation approvals on the shared workflow engine.

## Phase 8

- Use weighted milestones and preserve the approved observations that produced each milestone's current progress.
- Extend project file metadata and reuse Supabase Storage. Reserve unique object paths for file revisions and finalize only after validating the stored object's type and size.
- Keep company financial thresholds configurable for handover. Use the existing inventory transition after rechecking the purchase, allocation, and approval under lock.

## Phase 9

- Use an optional link from employee to staff identity. Keep confidential records and evidence behind separate grants.
- Reserve pending leave in a database transaction and require an explicit annual entitlement. Preserve the day-count basis of each application.
- Pin policy acknowledgments to immutable versions and use the existing staff account deactivation command at the end of an approved exit.
- Reuse shared task and approval services for development reviews. Require a configured policy reference before recording attendance. Defer payroll integration until its provider is confirmed.

## Phase 10 reporting decisions

- Query the operational modules under their existing RLS policies for both the screen and downloads. Keep the calculation definitions in the reporting module and use PostgreSQL numeric values for amounts.
- Compare equal-length reporting periods for dated measures. Show the evaluation timestamp for current balances, queues and stock. A historical snapshot can be a separate feature if Hall 7 later needs point-in-time reporting.
- Give KPI definitions named calculations and decimal targets. Derive actuals during reporting to keep values synchronized with the source records.
- Generate standard XLSX workbooks and use literal cells for text. When amounts exceed Excel’s 15-digit numeric precision, export them as text to preserve the source value.

## Phase 11 integration decisions

Use the existing Auth SMTP path for invitation and password messaging. Use durable jobs for business delivery through Resend, official Meta APIs and Google Calendar. Resend sends share the job ID as an idempotency key within the provider window. Ambiguous WhatsApp sends are held for reconciliation. Calendar IDs are deterministic across changes to the same record. Keep accounting and payroll interfaces pending company confirmation.

## Phase 12 portal decisions

Keep staff and customer sessions separate in the browser and share the existing Auth provider and business data. Use explicit, customer-owned projections instead of widening internal table RLS. Store customer evidence outside Finance payment transactions until staff enter the existing verification flow. Provide mobile-first navigation and camera capture within the existing web app. Keep confidential data out of offline caches.
