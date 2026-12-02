# Architecture

Hall 7 ERP is a Nuxt 4 modular monolith deployed as one Nitro Node server. Supabase provides one PostgreSQL database, managed Auth, and private Storage per environment.

```text
app/pages/                    Route adapters, sign-in, and system status
app/layouts/                  Public and staff shells
app/components/ui/            Shared primitives
app/features/auth/            Supabase browser session and Pinia staff context
app/features/core/            Staff, organization, workflow, task, and system views
server/api/v1/                Health, Auth, and whitelisted core route adapters
server/core/                  Configuration, API responses, validation, and Supabase
server/modules/core/          Staff context, scoped reads, and database error mapping
shared/                       Serializable contracts and Zod schemas
supabase/migrations/          Ordered PostgreSQL migrations
tests/                        Unit, browser, and PostgreSQL verification
```

Supabase Auth stores the browser session per tab. The app sends bearer tokens to Nitro, which verifies identity and resolves staff context. User-scoped requests retain the actor identity for RLS. A server-only client uses the secret key to send invitations. The email templates place one-time tokens in the fragment, which the browser clears before verifying with Auth.

Reads use `GET /api/v1/core/<resource>` with bounded pagination and parent filters for history, steps, and comments. Writes use `POST /api/v1/core/commands/<action>`. Nitro accepts registered actions, validates with Zod, and authorizes against the resource. Database commands repeat authorization and validate transitions within the write transaction. Navigation uses a permission summary. API access also depends on the record scope.

Use `apiHandler` with a static operation name. Success uses `{ data, requestId }`. Failures use `{ error: { code, message }, requestId }` with the HTTP status. Operational logs omit tokens, payloads, raw exceptions, connection details, and personal information. Business audit events use separate access-controlled storage.

Add future modules under `app/features/<module>` and `server/modules/<module>`. Keep route adapters thin and integrate through the owning service. Resolve access from trusted database relationships. Register workflow and task references through an authorized surface. Commit business mutations and audit events together.
