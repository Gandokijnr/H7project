# Business rules

- Hall 7 operates as one company in each deployment.
- A global staff administrator sends invitations. The invited person must verify their email and claim a valid, sent invitation. Roles are assigned separately.
- A department head must be an active member of that department. Transferring or deactivating the head clears the assignment. Reporting lines cannot form cycles.
- Published workflow versions contain one to twenty ordered steps with explicit approvers. Existing instances retain their version. Deactivated approvers cannot act. A pending step with a deactivated approver requires authorized reactivation. Delegation and reassignment of running approvals are deferred to Phase 6.
- The requester submits a draft and starts approval. Each approver acts in order. The last approval yields Approved. Rejection stops approval. Return allows correction and resubmission from the first step. Approved and Rejected instances can be marked Completed.
- Requesters cannot approve their own submissions. A stale revision cannot be reused for a decision. Workflow history, audit, and any notification commit with the state transition.
- Tasks begin Open, may move between Open and In Progress, and can become Completed. Completed tasks can be archived. Comments remain linked to the original task.
- Notifications belong to recipients. Marking them as read is idempotent. The approval inbox shows current pending assignments.
