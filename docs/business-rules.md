# Business rules

- Hall 7 operates as one company in each deployment.
- A global staff administrator sends invitations. The invited person must verify their email and claim a valid, sent invitation. Roles are assigned separately.
- A department head must be an active member of that department. Transferring or deactivating the head clears the assignment. Reporting lines cannot form cycles.
- Published workflow versions contain one to twenty ordered steps with explicit approvers. Existing instances retain their version. Deactivated approvers cannot act. A pending step with a deactivated approver requires authorized reactivation. Delegation and reassignment of running approvals are deferred to Phase 6.
- The requester submits a draft and starts approval. Each approver acts in order. The last approval yields Approved. Rejection stops approval. Return allows correction and resubmission from the first step. Approved and Rejected instances can be marked Completed.
- Requesters cannot approve their own submissions. A stale revision cannot be reused for a decision. Workflow history, audit, and any notification commit with the state transition.
- Tasks begin Open, may move between Open and In Progress, and can become Completed. Completed tasks can be archived. Comments remain linked to the original task.
- Notifications belong to recipients. Marking them as read is idempotent. The approval inbox shows current pending assignments.

## Project inventory

- The seeded portfolio is provisional. Vostra Park is inactive. Bridge Garnet and Bridge Peridot are children of Bridge Apartment and Town Houses.
- New units begin Available. The forward path is Available → Reserved → Sold → Allocated → Handed Over. Available and Unavailable can be toggled. Cancellation or expiry returns Reserved to Available. A due reservation cannot convert to a sale.
- Active projects accept new units, reservations, and lifecycle advances. Inactive and completed projects allow reservation cleanup and metadata edits. Archived projects are read-only. Archiving requires resolving open reservations and allocations.
- An optional reservation deadline can be entered. The expiry command processes up to 250 due records per project per request. Company confirmation is required before setting a default duration or scheduling automatic expiry.
- The sold summary includes Sold, Allocated, and Handed Over units. Counts on inactive projects describe recorded inventory status.

## Marketing and Sales

- A lead needs at least one phone or email. Comparison uses lowercase trimmed email and digit-normalized phone, including equivalent Nigerian local and +234 formats. Authorized managers can merge alternate contact records and preserve both timelines. A source with an open inspection, offer, or customer record requires separate resolution.
- Record a contact activity before Contacted. Booking requires an active interested project and assigned active representative. Record attendance and outcome at or after the appointment. Cancellation or a no-show returns the lead to Contacted.
- Qualification requires a conducted inspection and enough points from active criteria. Disqualification and manual returns require a reason. Return paths check inspection and offer state.
- A qualified lead can request an offer for a visible available or reserved unit in the active interested project. The lead reaches Offer Letter after the approved offer document is issued. A verified Finance payment advances the lead to Payment.
- Conversion copies existing lead contact details and preserves the original lead. Customer property associations are separate from sales, allocations, and verified payments.
- Forecast is the estimated transaction value weighted by its stage probability for visible open leads. New leads count a rolling seven days. Aging measures time in the current stage. Forecast values are estimates.

## Property finance

- Contract approval covers the agreed price, discount, and complete schedule. The schedule must total the agreed price after discount. Finance records its own contract price and preserves it when the asking price changes.
- Only an approved contract can activate. Invoices match one scheduled obligation. Line amounts must total that obligation. A void is recorded with a reason and leaves the historical invoice intact.
- Payment evidence and a configured approval are required before a different Finance verifier can finalize the decision. Pending and rejected transactions have zero effect on official balances.
- Verified payments are applied to outstanding obligations in due-date order. Excess verified collections are shown as credit. Refunds must reference a verified original and cannot exceed its remaining amount. A reversal offsets the remaining verified amount of a specified original payment. Each adjustment needs evidence, a reason, and approval. Original records are retained.
- A verified positive payment issues one numbered receipt and synchronizes the originating Sales lead to Payment. This stage records that a verified event occurred. The Finance summary reflects subsequent adjustments and actual current settlement.
- An approved adjustment that can no longer be applied against the original payment must be rejected at finalization. The attempted adjustment and its approval remain in history.
- Receipt reissue creates a new numbered revision with a reason and is unavailable after a verified adjustment to the original. Due reminders appear at 09:00 Lagos time on the obligation date and are suppressed when covered. Receipt notifications are visible to the recorder.
- Purchase and payment activity retain references to existing property and customer records. Unit stock and handover remain managed by the inventory lifecycle.

## Administration and document automation

- KYC replacements retain previous evidence and decisions. Only the current uploaded version can be reviewed. The uploader cannot review their own file. A rejection needs a reason.
- Administrators supply and publish approved text. Drafts use the latest published version at creation, fail when a referenced placeholder has no value, and reserve their reference before review. The draft document date is printed as supplied. The actual issue timestamp is recorded when authorized staff issue the approved version. Archived copies remain readable by authorized staff.
- An approved Sales offer supplies quoted terms before a purchase exists. Issuing its approved letter moves a qualified lead to Offer Letter. A later Finance-verified Payment stage is retained. Legacy offers with missing quote fields cannot populate those placeholders unless the corresponding authorized purchase exists.
- A project must have an explicit allocation rule. Eligibility uses net verified Finance payments and currently verified KYC when required. A pending request keeps its rule snapshot and is rechecked at finalization. An approved request that loses eligibility can be rejected with a reason. A reserved unit needs separate inventory resolution because existing reservations lack a customer link.
- Allocation writes the existing active inventory allocation and updates the stock status. Contracted units use the Administration allocation path. Administrative handover tracks planning and record status. Construction handover remains in Phase 8.

## Advanced workflow and legal rules

- Parallel approval requires every pending approver at a step before the next step starts. A rejection or return closes the current approval round. Requesters cannot approve their own submissions.
- A reassignment requires a reason, an eligible replacement, and the current workflow revision. It leaves the step deadline intact.
- Legal agreements use Hall 7 supplied templates and configured review workflows. Revisions keep the customer, project, unit, and purchase context and preserve earlier versions.

## Client Relations

- A ticket progresses through Open, Assigned, In Progress, Resolved, and Closed. Resolution requires notes. Reopening requires a reason and a new resolution deadline, starts a fresh cycle, and keeps prior history.
- The start of work records the first response. Dashboard averages use each ticket's current cycle. An overdue response or resolution triggers one notification per matching supervisor and cycle.
- Internal notes require the internal communication grant. A customer communication label describes an interaction that staff recorded. Survey ratings represent recorded feedback on a five-point scale.

## Construction

- Approved progress is the weighted average of approved milestone percentages. A planned dependency normally finishes before successor work begins. A manager can explicitly permit overlap.
- A separate staff member applies the shared workflow's decision. Pending updates leave recorded progress unchanged. Approved repair evidence closes the defect.
- Handover requires an allocated unit, scheduled date, completed company checklist, applicable issued documents, cleared defects, approved workflow, and a filed unit acknowledgment. Finance eligibility is checked at submission and completion using the configured threshold and net verified payments.

## Human Resources

- An employee can be hired and onboarded without an ERP account. Account deactivation preserves the employee record, and existing account links cannot be transferred to another employee.
- HR supplies entitlements by employee, leave type, and year. Leave types choose calendar days or Monday through Friday without a holiday calendar. Applications spanning a year boundary must be split. Pending requests reserve days and overlap is blocked when either participating leave policy requires it.
- Checklist completion requires the relevant filed document or acknowledged policy where the item calls for it. Available policy text is published with an effective date and acknowledgment is recorded against its exact version.
- Exit completion requires the approved workflow, due effective date, and checklist clearance. An authorized operator can file an interview record. Linked account deactivation uses the existing staff checks.
- Attendance starts with a company-approved recording method and policy reference. Performance feedback comes from the employee. A named reviewer submits assessment outcomes for approval.

## Phase 10 reporting calculations

| Measure                                       | Calculation and date basis                                                                                                                                                 |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Active developments and inventory             | Current active project count and visible unit counts by current status. The total includes unavailable units.                                                              |
| Leads acquired and conversion                 | Non-merged leads by creation date. A conversion is a currently linked customer. The rate divides converted leads by all leads in the same cohort.                          |
| Weighted revenue forecast                     | Estimated transaction value multiplied by the current configured stage probability for open leads in the acquisition cohort. Payment and disqualified stages are excluded. |
| Active contracted value                       | Agreed price less approved discount for currently active purchases, grouped by purchase date.                                                                              |
| Net verified collections                      | Verified payments less verified refunds and reversals, grouped by transaction date. A status filter can restrict the transactions in scope.                                |
| Outstanding balances and overdue installments | Current amounts from Finance’s authoritative balance views. Purchase dates and payment status do not restrict these current balances.                                      |
| Construction                                  | Current progress weighted by milestone weights. A milestone is delayed if it has no actual finish and its planned finish is before today.                                  |
| Client complaints                             | Complaint intake by creation date and current open complaint queue. A department filter follows the ticket’s assigned department.                                          |
| Employee KPIs                                 | Approved employee KPI reviews with an actual and target, grouped by period end. The rate is the share with actual at least target.                                         |
| Task performance                              | Task completion uses non-archived tasks created in the period and their current completion status. Department workloads count currently open and overdue tasks.            |
| Document issuance                             | Count of documents with an issue timestamp in the period. Pending Legal and Document Control measures are current queues.                                                  |

All period boundaries use Africa/Lagos and include both selected dates. The immediately preceding comparison contains the same number of days. A missing comparison for a current snapshot means there is no historical snapshot. Dated cohorts use present-day record states where noted. This means a prior cohort’s conversion, active contracted value, or forecast can change as operations update.

Staff filters follow the responsible person on each metric, such as project manager, sales representative, author, owner, task assignee or approver. Finance uses the purchase’s sales representative. A property type filter requires a matching category or linked unit and excludes work queues without a type relationship. HR measures are available without project or property type restrictions. Payment status applies to payment transactions only.

KPI definitions use reviewed calculation codes and a company-configured target and direction. Compare the actual with the target using the configured direction. Evaluation requires the exact department and dates with other filters cleared. A calculation with no observation or insufficient department-wide operational access shows **No data**.

## Phase 11 automation rules

Outbound rules require explicit activation and customer or lead consent for customer-facing channels. Consent and reminder eligibility are rechecked before dispatch. Approved WhatsApp templates and generic document availability notices keep protected documents in their existing private repository. Duplicate website, Meta and WhatsApp leads preserve the existing CRM record and assignment. The approved source can name a default representative. The worker records an unassigned lead if that representative is inactive.

## Phase 12 portal rules

Staff invite the email already on the CRM customer record. Confirmed ownership, an active association and a valid session are required for access. Staff release eligible issued documents explicitly. Receipt and invoice visibility follows Finance status. Evidence uploads enter review and leave balances unchanged. Client Relations handles customer-created cases. Signing consent is tied to the released agreement digest and completion requires a signed provider attestation.
