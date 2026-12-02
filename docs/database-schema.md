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
