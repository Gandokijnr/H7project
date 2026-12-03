# Permissions

Supabase Auth verifies identity. ERP access also requires an active staff profile and a current Auth session. New staff receive no role grants until an administrator assigns them. Staff may update their display name and view their tasks, workflow requests, current approvals, and notifications. Active staff can resolve names through the staff directory.

| Role assignment scope | Evaluation                                                                                   |
| --------------------- | -------------------------------------------------------------------------------------------- |
| Global                | The permission applies across the organization.                                              |
| Department            | The record must have the matching department ID.                                             |
| Assigned              | The actor must be the assignee, requester, or current approver, as defined by the operation. |
| Project               | The record must be anchored to the matching registered project ID.                           |

The catalog supports View, Create, Edit, Submit, Approve, Reject, Export, Archive, and Manage. The catalog includes verbs for future modules. Phase 1 implements task archival and has no general-purpose export endpoint.

| Operation                                      | Permission and constraint                                                                                                           |
| ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Staff invitation and administration            | Global `staff.manage`.                                                                                                              |
| Department creation and head assignment        | Global `departments.manage`. Heads must be active department members.                                                               |
| Role configuration, assignment, and revocation | Global `roles.manage`. This highly privileged grant can confer global system authority.                                             |
| Workflow publishing                            | `workflows.manage` in the definition scope.                                                                                         |
| Workflow submission and start                  | `workflows.submit` and the requester must act.                                                                                      |
| Approval, rejection, or return                 | `workflows.approve` or `workflows.reject`, current assignment, and matching scope.                                                  |
| Tasks                                          | `tasks.create` to assign, `tasks.manage` to edit details, `tasks.edit` to change status or comment, and `tasks.archive` to archive. |
| Settings and record references                 | Global `settings.manage`.                                                                                                           |
| Audit history                                  | Global `audit.view`.                                                                                                                |

Nitro checks caller identity and permissions and validates inputs. The database repeats command checks, uses RLS for reads, and denies direct table writes. The bootstrap role is immutable. The application prevents removal or deactivation of the last active global system administrator. Workflow authority also requires the current step assignment. Staff cannot approve their own requests.

Deactivation denies access immediately. Reactivation requires a newly created Auth session. The Auth identity remains available for history. Email signup and confirmation allow the designated first administrator to claim the initial role. The database matches the confirmed Auth email against a private setup record. Subsequent staff access requires an invitation. Keep anonymous Auth disabled.

## Phase 2

Portfolio reads use `projects.view` or `projects.manage`. Inventory reads use `inventory.view` or `inventory.manage` and expose the associated project. `projects.create` applies globally or to the portfolio department. Edit and archive have separate grants. `inventory.create` and `inventory.edit` control metadata. `inventory.manage` also controls reservation and lifecycle commands. Global `property_types.manage` controls the shared catalog.

Project and department scopes match stored IDs. Assigned scope matches the project manager. File uploads require management permission on the project or unit. Finalized files inherit read access from their project or unit. Private Storage policies restrict access to matching inventory object paths.

## Phase 3

`sales.view` and `sales.manage` enable CRM reads within the caller scope. `sales.create` permits individual registration and CSV imports. `sales.edit` permits operations on visible in-scope leads, including activities, inspections, qualification, and conversion. Assigned scope matches the current representative. `sales.manage` in global, Sales department, or the matching project scope permits assignment and merging. Global or Sales department management controls shared settings.

Project and unit selectors use their existing project and inventory read grants. Offer submission also requires the existing workflow create and submit grants. Approvers need the normal workflow grant and current step assignment. Sales commands cannot verify a payment or move any lead into Payment.

## Phase 4

- `finance.view` enables scoped reads of purchases, balances, invoices, evidence, receipts, and reporting. Project and department grants follow the purchase. Assigned read scope matches its recorded sales representative.
- `finance.manage` authorizes contract drafts, activation, invoices, and receipt reissues. Global or Finance department management controls shared workflow and method settings.
- `finance.record` authorizes recording transactions, evidence uploads, and submitting one's recorded payments. Requesters also require workflow create and submit grants.
- `finance.verify` authorizes finalizing the workflow result. The recorder cannot finalize their own transaction, and existing workflow grants and explicit approver assignment still govern approval.
- Sales and Administration need explicit Finance grants for Finance operations. Direct client writes to financial records are denied.

## Phase 5

- `admin.view` opens authorized client portfolios, issued documents, and allocation records. Sales and Finance sections follow their own grants. Global, department, project, and assigned scopes use the existing role engine.
- `admin.manage` edits the source customer address, publishes approved template versions, and configures KYC requirements. Project-scoped managers may configure their project's allocation rule.
- `admin.kyc` authorizes private evidence access and uploads. `admin.kyc_review` also authorizes independent review. A general portfolio viewer has no KYC file access.
- `admin.documents` drafts and submits authored documents. `admin.issue` issues approved documents, records workflow rejection or return, and archives issued records. Draft and PDF access are scoped separately. Only issued or archived documents can be downloaded as PDFs.
- `admin.allocate` requests and resolves allocations. Requesters also need Finance read access and the existing workflow grants when required. `admin.handover` updates administrative handover records.

## Advanced workflow and legal access

Pending parallel approvers use the same workflow permissions and scope as sequential approvers. A scoped workflow manager can reassign a pending decision to an eligible staff member. Agreement drafts, issuance, and revisions use the existing Administration document permissions. Use a separate review step for Legal and assign approved reviewers before publishing an agreement template.

## Client Relations

- `relations.view` grants scoped access. Customer contact details and communications require profile scope. Assigned ticket staff can work on tickets within their grants.
- `relations.edit` permits authorized ticket transitions, communication entries, and satisfaction responses. `relations.manage` controls assignment and escalation. Global management controls the shared categories, questionnaires, and escalation rules.
- `relations.internal` is required in addition to profile access for internal communications. Existing Finance and Administration permissions still control balances and document downloads.
- Only the database scheduler and service role can invoke overdue escalation. Recipient notifications grant no access to the underlying customer record by themselves.

## Construction

- Grant the appropriate existing Projects access and scoped `construction.view`, `construction.record`, `construction.manage`, or `construction.approve` permissions. Construction scopes are evaluated against the owning project.
- Staff submitting records to review also need the existing workflow create and submit permissions. Assigned approvers use their existing workflow decision permissions.
- Construction handover requires both the applicable construction permission and scoped `admin.handover`. Private file access follows the project permission and upload ownership.

## Human Resources

- `hr.view` and `hr.manage` use department or global scope. `hr.confidential` separately controls contact details, employee evidence, attendance, and exit interviews. An active employee with a linked login can access their own permitted records.
- `hr.discipline` is required along with explicit case assignment or authorship to view a disciplinary record and its evidence. The named reviewer applies the approved workflow outcome.
- `hr.finalize` controls post-approval finalization. An active ERP account link or deactivation also requires the existing `staff.manage` grant. Exit completion invalidates old sessions through the existing staff command.
- Assigned reviewers can view their development records. Confidential HR staff can view records in scope. Employees can give feedback on open performance reviews and see approved outcomes.

## Phase 10 reporting permissions

| Permission         | Effect                                                                               |
| ------------------ | ------------------------------------------------------------------------------------ |
| `reporting.view`   | Open Management reporting and read reporting KPI definitions.                        |
| `reporting.export` | Download data visible to the caller as PDF, CSV or Excel. Requires `reporting.view`. |
| `reporting.manage` | Create or edit department KPI definitions. Requires `reporting.view`.                |

Grant these capabilities at global scope. System Administrators receive them through the migration. Operational grants still determine which source rows an employee can include in a report. A global reporting grant alone provides no access to protected Finance, CRM, HR, Administration or project records. KPI results that represent an entire department require operational access at that department or global scope. **My work** is available to active staff and reads only their assigned work or own employee data using the existing RLS policies. Dashboard and download responses are private and uncached.

## Phase 11 integration permissions

The global `integrations.manage` grant allows authorized staff to manage rules and consent and view redacted job history. It grants neither provider credentials nor access to request bodies. The worker and webhook RPCs are service-role only. Provider callbacks require raw-body signature verification. External intake uses independently scoped signing credentials and an authenticated source-based rate limit.

## Phase 12 portal permissions

The global `portal.manage` grant authorizes invitation, access control, document release, signing setup and portal support deadlines. The portal projection resolves ownership from the authenticated Auth UUID and current CRM association, so customer API requests carry no selectable owner. Staff submission review follows the existing Finance and Client Relations grants. Private attachments require role or owner checks before a short-lived download is issued.
