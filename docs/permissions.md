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

Deactivation denies access immediately. Reactivation requires a newly created Auth session. The Auth identity remains available for history. Disable public signup and anonymous Auth in every environment. The private Storage bucket has no ERP object grants.
