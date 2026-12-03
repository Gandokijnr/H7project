# Hall 7 ERP

Hall 7 ERP is a single-company, workflow-driven application. The staff workspace includes organization and access administration, sequential approvals, tasks, notifications, and audit history.

## Local development

Use Node.js 24 LTS and npm. A Docker-compatible runtime is required for local Supabase.

```sh
npm ci
npm run db:start
npx supabase status
```

Copy `.env.development.example` to `.env`. Set `NUXT_SUPABASE_URL` and `NUXT_SUPABASE_PUBLISHABLE_KEY` to the local API URL and publishable key. Set the server-only `NUXT_SUPABASE_SECRET_KEY` to the local secret key and `NUXT_APP_ORIGIN=http://localhost:3000` for staff invitations. Start the app with `npm run dev`. The home page reports connectivity and links to staff sign-in. To use the status shell independently, set `NUXT_APP_ENVIRONMENT=development` and leave the Supabase URL and keys empty.

Running `npm run dev` defaults to the development environment when `NUXT_APP_ENVIRONMENT` is unset. Set it explicitly when starting a built server.

## Create the first administrator

1. Apply the database migrations. In Supabase Auth, enable email signup and email confirmations, set the Site URL to the app origin, and allow redirects to `<app-origin>/auth/password`.
2. In the intended Supabase project, a trusted database operator designates the first administrator using `insert into erp_private.first_admin_email(email) values ('admin@example.test');`. Use the intended address in lowercase. The address is stored privately and the database requires a verified match to claim first-administrator access.
3. Open `/hall7_ipass` and register with the designated email address, name, and password of at least 12 characters. Follow the confirmation email to complete the one-time claim.
4. Sign in at `/auth/login`. Use **Staff** to invite users, **Departments** to manage teams and heads, and **Roles and permissions** to grant access. Subsequent ERP staff access requires an invitation.

The trusted-operator alternative remains available: create a confirmed Auth user, then run `psql -v staff_email=admin@example.test -v "staff_name=System Administrator" -f supabase/bootstrap-administrator.sql` as a trusted project database operator.

Local Supabase captures confirmation, invitation, and reset emails in Mailpit on port 54324. The CLI config points to the checked-in [confirmation template](supabase/templates/confirmation.html), [invite template](supabase/templates/invite.html), and [recovery template](supabase/templates/recovery.html). Configure matching templates in each hosted project. Keep email confirmations enabled and anonymous Auth disabled. Public Auth signup is enabled to support initial administrator registration; after setup, further signups remain uninvited and cannot enter the ERP workspace. [Supabase Auth email templates](https://supabase.com/docs/guides/auth/auth-email-templates)

| Command                           | Purpose                                                                          |
| --------------------------------- | -------------------------------------------------------------------------------- |
| `npm run db:start`                | Start local Supabase and apply pending migrations                                |
| `npm run db:reset`                | Recreate the local database and replay migrations, discarding local data         |
| `npm run lint`                    | Run ESLint                                                                       |
| `npm run format:check`            | Check Prettier formatting                                                        |
| `npm run typecheck`               | Check Nuxt and TypeScript types                                                  |
| `npm run test:unit`               | Run Vitest                                                                       |
| `npx playwright install chromium` | Install the Playwright browser                                                   |
| `npm run test:e2e`                | Verify the shell and API in disconnected development. Run `npm run build` first. |
| `npm run build`                   | Build the Nitro Node server                                                      |

For Playwright against local Supabase, export the two Supabase variables in the test process and set `HALL7_E2E_SUPABASE=1` before running `npm run test:e2e`. The CI workflow also runs this check after starting Supabase. `GET /api/v1/health/live` checks the application. `GET /api/v1/health/ready` executes a migrated PostgreSQL function through Supabase and returns HTTP 200 only if it succeeds.

To run Playwright with an installed Microsoft Edge browser, set `HALL7_E2E_BROWSER_CHANNEL=msedge`.

The full staff acceptance suite needs a disposable local Supabase stack, Mailpit, and `psql`. Export the local URL, publishable and secret keys, `NUXT_APP_ORIGIN=http://localhost:3000`, `HALL7_E2E_SUPABASE=1`, `HALL7_E2E_STAFF=1`, `HALL7_E2E_DB_URL` from Supabase status, and `HALL7_E2E_MAIL_URL=http://127.0.0.1:54324`. Run `npm run test:e2e` after building. This suite creates test users and business records. Run the rollback-only SQL checks separately with `psql -v ON_ERROR_STOP=1 -f tests/database/bootstrap.sql` and the other scripts in `tests/database`.

## Staging and production

Use a dedicated Supabase project for each environment. Configure the deployment platform using the variable names in `.env.staging.example` or `.env.production.example`. Set each deployment's HTTPS Supabase origin, publishable key, server-only secret key, and matching HTTPS application origin. The runtime loads credentials from the deployment environment.

Vercel builds use Nitro's Vercel preset and emit `.vercel/output`; leave Vercel's custom Output Directory unset rather than pointing it at `dist`.

### Resend for hosted Auth email

Verify a Hall 7 sending domain in Resend. In the target Supabase project's **Authentication → Emails → SMTP Settings**, enable custom SMTP and enter these values. [Resend setup for Supabase](https://resend.com/blog/how-to-configure-supabase-to-send-emails-from-your-domain)

| Setting        | Value                                    |
| -------------- | ---------------------------------------- |
| Sender name    | Hall 7 ERP                               |
| Sender address | An address on the verified Resend domain |
| Host           | `smtp.resend.com`                        |
| Port           | `465`                                    |
| Username       | `resend`                                 |
| Password       | A Resend API key with sending access     |

Store the key in the Supabase SMTP password field. Use the checked-in Auth templates and allow the deployment's `/auth/password` URL. For delivery verification, send an invitation to an approved test mailbox, check its status in Resend, and open the link to verify that it reaches Hall 7's password setup page. If sending fails, review the corresponding `/invite` entry in Supabase Auth logs. [Supabase SMTP setup](https://supabase.com/docs/guides/auth/auth-smtp)

From an isolated checkout, link the CLI to the intended project using `npx supabase link --project-ref <ref>`. Review the target and pending migrations with `npx supabase db push --remote --dry-run` before running `npx supabase db push --remote`. Apply each release to staging before production. Deployment credentials and database passwords belong in the deployment secret store.

Run `npm run build`, then start the server with `node .output/server/index.mjs` with the runtime variables already exported. The built Node server reads environment variables from its process. Check liveness and readiness after deployment.

## Project documentation

- [Architecture](docs/architecture.md)
- [Database schema](docs/database-schema.md)
- [Business rules](docs/business-rules.md)
- [Permissions](docs/permissions.md)
- [Implementation progress](docs/implementation-progress.md)
- [Decision log](docs/decision-log.md)

Local tooling follows the [Supabase CLI guide](https://supabase.com/docs/guides/local-development). Update the six documents above and this README as part of each implementation phase.

## Project inventory

Open **Projects** to review the provisional portfolio, confirm project details, create units, and manage availability. Use **Property types** to manage the shared catalog. Project photographs and supporting files use private Storage and accept PDF, JPEG, PNG, and WebP files up to 10 MiB.

Apply `20261202060000_project_inventory.sql` before `20261202070000_inventory_commands.sql`. If the Supabase SQL Editor reports `relation "public.project_files" does not exist`, check the selected project with `select to_regclass('public.project_files');`. A null result means the Phase 2 table migration is missing or did not finish. Apply the missing migrations in filename order. If you applied SQL manually, confirm which migrations finished before rerunning them or switching to CLI-based deployment.

Run the rollback-only inventory checks with `psql -v ON_ERROR_STOP=1 -f tests/database/inventory.sql` against a disposable migrated database. CI runs these checks after starting Supabase.

## Marketing and Sales CRM

Open **Marketing and Sales** for the pipeline, dashboard, and customer records. Sales managers configure qualification criteria, pipeline probabilities, and a published offer workflow in **Sales settings**. The staff submitting offers need the existing workflow create and submit grants. Approvers use the existing Approval inbox.

For CSV import, use a header row with `full_name`, `source`, and at least one of `phone` or `email`. Optional headers are `project_id`, `property_type_id`, `unit_id`, `budget`, `estimated_value`, `follow_up_at`, and `notes`. Use the source keys `website`, `meta_ads`, `whatsapp`, `calls`, `walk_ins`, `referrals`, and `events`. Follow-up timestamps need an ISO offset. Each batch is limited to 250 rows and is rolled back if a row is invalid or duplicates an existing lead.

Run the rollback-only sales checks with `psql -v ON_ERROR_STOP=1 -f tests/database/sales.sql` against a disposable migrated database.

## Finance

Open **Finance** for property purchases, invoices, payments, receipts, and the collections dashboard. In **Finance settings**, select published contract and payment approval workflows and configure approved payment methods. Give Finance staff the matching role grants and use the existing workflow permissions for submission and approval. Recorders need someone else with verification authority to finalize a payment.

A purchase draft requires an existing customer and unit, a sales representative on the original lead, and a schedule that totals the agreed price after the proposed discount. Submit the draft for approval and activate it after approval. For payments, record the transaction, attach evidence, submit for verification, and finalize the approved or rejected decision.

Run the rollback-only finance checks with `psql -v ON_ERROR_STOP=1 -f tests/database/finance.sql` against a disposable migrated database.

## Administration and MVP staging

Open **Administration** to view client portfolios, upload and review private KYC, draft and issue documents, request allocations, and record administrative handover status. Publish approved company text in Administration settings, and configure the document approvals and per-project allocation rules before training stakeholders.

Phase 5 accepts approved UTF-8 plain-text templates, either pasted or uploaded as `.txt`. The application supplies field values and PDF layout. It does not author company terms. Follow the [staging runbook](docs/staging.md) for deployment and stakeholder acceptance. The rollback-only MVP database test is `tests/database/administration.sql`.

Use `.env.staging.example` to configure a separate staging deployment. Run `npm run test:staging` before stakeholder testing and record the hosted results alongside the local evidence in [implementation progress](docs/implementation-progress.md).

## Client Relations

Open **Client Relations** to review customer communications, manage requests and complaints, or record satisfaction feedback. In **Settings**, publish categories and questionnaires and configure supervisors and deadline rules before processing tickets. Use the [staging runbook](docs/staging.md) to verify the scheduler and cross-department ticket handoff.

## Construction

Open an existing project and choose **Construction**. Configure its published approval workflow, initialize the standard stages, and set milestone weights. Use **Files** for private resumable uploads. The [staging runbook](docs/staging.md) covers upload verification and the handover checks.

## Human Resources

Open **Human Resources** for scoped employee records, leave, onboarding and exit, policies, development, and attendance. Use **Policies → HR configuration** to select published workflows and configure leave types and checklists. Enter Hall 7's approved entitlements and attendance methods before use. Follow the [HR staging checks](docs/staging.md) before rollout.

If the SQL Editor reports a duplicate `hr.view` permission, check whether the HR schema is already present before rerunning a migration. The permission and System administrator grant seeds tolerate existing records. Apply only missing migrations. For a project managed through the Supabase CLI, check the remote migration history before pushing.

## Management reporting

Open **Management reporting** in the staff workspace for the executive summary and departmental reports. Choose a period, then apply any project, department, staff, property type or payment status filters. The report displays an equally long preceding period for dated measures and an update time for current snapshots. PDF, CSV and Excel downloads require a separate export permission.

**My work** shows a signed-in employee’s own task deadlines, approval queue, notifications, assigned leads and tickets, and approved personal KPI results when available. Reporting uses the existing operational access rules. Deploy the migrations in filename order, including `20261203140000_management_reporting.sql`, before enabling Phase 10 on staging.

## Integrations

Use **Integrations** to configure approved rules, record consent, and review automated delivery and retries. Deploy the Phase 11 migration and configure credentials and a scheduled worker using the [integration setup and acceptance guide](docs/integrations.md).

## Customer portal

Customers sign in at `/portal` after an invitation from staff. Open **Customer portal** in the staff workspace to issue invitations, release documents, and review submitted evidence and support attachments. [Portal setup and acceptance guide](docs/client-portal.md)
