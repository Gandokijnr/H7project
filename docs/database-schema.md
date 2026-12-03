# Database schema

Use lower snake case, plural tables, UUID entity keys, `*_id` foreign keys, and `timestamptz` for instants. Keep private objects outside exposed schemas. Review migrations as forward changes and replay locally before staging and production. Apply fixes in a new migration after release.

| Migration                               | Objects and relationships                                                                                                                                                                               |
| --------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `20261202000000_foundation.sql`         | Readiness RPC and private `erp-private` Storage bucket.                                                                                                                                                 |
| `20261202010000_staff_and_access.sql`   | Staff linked to Auth users and sessions, departments, managers, permissions and scoped role grants, settings, references, and audit. The private schema holds staff invitations and permission helpers. |
| `20261202020000_staff_commands.sql`     | Staff, department, role, and settings mutations. Serializes organization changes and protects the last global administrator.                                                                            |
| `20261202030000_workflow_and_tasks.sql` | Workflow definitions, immutable versions, steps, instances, history, tasks, comments, and notifications.                                                                                                |
| `20261202040000_workflow_commands.sql`  | Workflow publishing and transitions. Locks each instance before checking its revision and updating it.                                                                                                  |
| `20261202050000_task_commands.sql`      | Task and notification commands, whitelisted authorization and command dispatch, and scoped directory and reference lookups.                                                                             |

A record reference maps a future module type and record UUID to trusted department and project context. Workflows derive scope from the definition and optional reference. Tasks derive scope from a linked workflow, a reference, or the original assignee department. Scope remains attached to the operational record.

Audit events store actor, action, target, timestamp, an optional workflow ID, and allowlisted previous and updated values. App roles have no write grants. Passwords, tokens, email addresses, free-form titles, and comment bodies are excluded from audit snapshots.

## Phase 2

| Object                                     | Contract                                                                                                                                           |
| ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| `projects`                                 | Unique uppercase reference, self-referencing parent, staff manager, department, status, confirmation flag, and timestamps.                         |
| `property_types`                           | Case-insensitive unique name and active flag.                                                                                                      |
| `property_units`                           | Unique reference, fixed project, type, area in square metres, and `numeric(16,2)` NGN asking price. The API serializes amounts as decimal strings. |
| `unit_reservations` and `unit_allocations` | Partial unique indexes allow one active row of each kind per unit.                                                                                 |
| `project_availability`                     | Security-invoker counts using the same RLS scope as units.                                                                                         |
| `project_files`                            | Scoped metadata for private Storage objects. Pending metadata becomes visible after the matching object is finalized.                              |

Migrations `20261202060000_project_inventory.sql` and `20261202070000_inventory_commands.sql` add the schema, seeds, policies, and commands. Project locking serializes lifecycle operations and project status updates. Pricing and status history use `audit_events`.

## Phase 3

- `sales_leads` stores normalized contact keys, pipeline data, and an optional merge target. Partial unique indexes protect active phone and email identities. Merged keys remain detectable.
- `sales_activity` retains both the visible lead and original lead IDs. `sales_inspections` links to an existing task and notification and enforces one open appointment per lead.
- `sales_criteria`, `sales_settings`, and `sales_forecast_probabilities` hold administrator configuration.
- `sales_offers` links a lead and existing property unit to a workflow instance. `sales_customers` keeps the original lead FK and `sales_customer_properties` supports multiple units per customer.
- `notifications.deliver_at` controls when a recipient sees a reminder. `sales_dashboard()` calculates scoped stage totals and estimated NGN forecast values.

Apply migrations `20261202080000_sales_crm.sql`, `20261202090000_sales_commands.sql`, and `20261202100000_sales_dashboard.sql` in that order.

## Phase 4

Apply `20261202110000_finance.sql`, `20261202120000_finance_commands.sql`, `20261202130000_finance_reporting.sql`, and `20261202140000_finance_access.sql` in filename order.

| Object                               | Purpose                                                                                                                                                                                                 |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `finance_purchases`                  | Customer, project, unit and representative references, agreed price and discount, contract snapshot, workflow reference and status. A partial unique index allows one active Finance purchase per unit. |
| `finance_installments`               | User-defined deposit, installment, or full-payment obligations and dates.                                                                                                                               |
| `finance_invoices`                   | Numbered invoice, schedule link, line items, due date, issuer, snapshot, and void status.                                                                                                               |
| `finance_payments`                   | Normalized unique transaction reference, method, amount, dates, reviewer, outcome, and prior-payment reference for adjustments.                                                                         |
| `finance_receipts`                   | Numbered immutable receipt revisions with issuer and transaction snapshots.                                                                                                                             |
| `finance_evidence`                   | Scoped metadata for private payment evidence.                                                                                                                                                           |
| `finance_balances` and related views | Exact verified totals, overdue balances, credits, completion, and schedule and invoice positions.                                                                                                       |

Amounts are stored as `numeric(16,2)` and serialized as decimal strings. The dashboard aggregates signed verified transactions by payment date and projects and calculates current balances for contracts in the selected purchase-date cohort.

## Phase 5

Apply `20261202150000_administration.sql`, `20261202160000_administration_commands.sql`, and `20261202170000_administration_integration.sql` in filename order.

## Initial administrator

Apply the first-admin migrations through `20261203010000_restrict_first_admin_signup.sql`. Public claims require the email in `erp_private.first_admin_email` to match the confirmed Auth email. The claim is serialized with staff invitation operations and records a permanent completion marker.

## Phase 6 increments

- Workflow steps store additional approvers and an optional deadline in hours. Instances store the current pending approvers and calculated due date. History stores optional decision and reassignment comments.
- Administration documents store a SHA-256 digest of the UTF-8 body and, for legal revisions, an optional unique predecessor reference. The document digest covers the stored text. An electronic signature will require separate evidence for the exact signed artifact.

## Client Relations

- `relations_officers` associates a staff officer with an existing Sales customer. `relations_tickets` stores references, assignment, deadlines, and lifecycle revision. `relations_ticket_history` preserves decisions and notes across reopened cycles.
- `relations_communications` distinguishes internal notes from customer communications. Ticket and communication attachments reference existing Administration documents.
- `relations_rules` and `relations_escalations` store supervisor rules and one notification event per ticket cycle, deadline, and recipient.
- `relations_questionnaires` stores rating and feedback prompts. `relations_surveys` links each recorded answer to one existing ticket, interaction, or fully paid active purchase.

## Construction

- `construction_plans`, `construction_stages`, and `construction_milestones` hold the per-project workflow, stage order, milestone scope, dependency, schedule, weight, and approved progress.
- `construction_submissions` retains reports, progress submissions, repair evidence, and updates. `construction_defects` tracks repairs through inspection. `construction_update_purchases` links approved updates to existing purchases.
- `project_files` stores construction classification, size, and revision metadata. The private `erp-construction` bucket uses distinct paths for each version.
- `construction_handover_policies` stores the company checklist, required document kinds, and configured payment threshold. `admin_handovers` holds the approval reference, frozen policy snapshot, and filed acknowledgment.

## Human Resources

- `hr_employees` stores employee references, employment details, manager, and optional staff identity. `hr_employee_private` stores restricted contact and personal details.
- `hr_leave_types`, `hr_entitlements`, and `hr_leave` store configured policy and requests. The scoped `hr_leave_balances` view separates approved use and pending reservations.
- `hr_checklists`, `hr_processes`, and `hr_process_items` support onboarding and exit through existing staff tasks. `hr_exit_interviews`, `hr_discipline`, and `hr_employee_files` keep confidential evidence scoped.
- `hr_policies` and `hr_policy_versions` store reviewed versions and effective dates. `hr_acknowledgments` identifies the exact version and records any filed offline evidence.
- `hr_development_templates` and `hr_development` store probation, performance, KPI, and training reviews. `hr_attendance_methods` records the approved policy reference for each method used by `hr_attendance`.

- `sales_customers.address` extends the source customer record. `sales_offers.quoted_price` and `quoted_terms` capture approved offer inputs submitted in Sales.
- `admin_kyc_types` defines configurable requirements. `admin_kyc_files` stores private upload and review metadata with a previous-version link and at most one current file per type and customer.
- `admin_templates` and `admin_template_versions` preserve approved source text, numbering rules, workflow version, publisher, and signatory. Private counters are keyed by prefix and year segment.
- `admin_documents` preserves the source version, linked records, rendered body, immutable reference, author, issue details, approval and archive status.
- `admin_allocation_rules` stores explicit per-project thresholds, KYC requirements, and an optional approval workflow. `admin_allocations` references the existing Finance purchase and Stock allocation. `admin_handovers` records administrative status.
- `erp_mvp_ready()` confirms availability of the MVP schema through Supabase. The app readiness endpoint uses it from Phase 5.

## Phase 10 reporting objects

- `reporting_department_sources` links module attribution to stable department IDs. Sales, Finance and Administration use the IDs configured by their operational modules. Legal and Document Control use the matching department at migration time.
- `reporting_kpis` stores the name, description, approved calculation identifier, decimal target, direction, department, and inclusive reporting period. A department cannot reuse a KPI name within the same period. The actual and status are computed from operational records each time the exact department period is selected.
- `management_report(date,date,uuid,uuid,uuid,uuid,text,text)` is a security-invoker reporting function. It returns dated and snapshot metrics, actionable department tasks, workloads and KPI results. Amounts and KPI targets are returned as decimal strings.
- `save_reporting_kpi(jsonb)` enforces the management permission and records changes through the centralized audit function. Authenticated roles have read access through RLS and save through that RPC.
- Date indexes cover lead acquisitions, Finance purchases and payments, tickets and department task creation. Existing project, assignment and purchase indexes remain in use.

## Phase 11 integration objects

The private integration tables store event rules, queued jobs, attempts and delivery state, webhook IDs, short-lived intake rate counters, worker heartbeats, and consent evidence references. Lead jobs clear the inbound contact payload after processing. Jobs are unique by channel and event key. Provider webhook IDs are unique per source and delivery callbacks can reconcile before or after the corresponding worker acknowledges a send.

## Phase 12 portal data

Private tables store the CRM customer to Auth UUID binding, issued document releases, signing link and evidence state, support policy, and upload metadata. Client Relations tickets, messages and survey responses record customer origin without assigning a fictitious staff user. Finance purchase, installment, receipt and verified payment tables remain authoritative.
