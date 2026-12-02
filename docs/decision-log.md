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
