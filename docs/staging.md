# MVP stakeholder staging

## Provisioning

1. Provision a dedicated Supabase staging project with separate staff, Storage, and database credentials. Use synthetic or expressly approved acceptance data.
2. Apply the migrations in filename order, ending with `20261203000000_public_first_admin_signup.sql`. When using the SQL Editor, apply only missing migrations. Use the linked CLI migration workflow when the database migration history is already maintained by the CLI.
3. Configure the Node 24 hosting service with `NUXT_APP_ENVIRONMENT=staging` and the settings in `.env.staging.example`. Supply the staging Supabase URL and keys and the HTTPS app origin. Keep the secret key in the hosting secret store. Build with `npm ci` and `npm run build`, then start `node .output/server/index.mjs`.
4. Configure staging Supabase Auth with email signup and email confirmations enabled, the staging site origin, the `/auth/password` redirect, and the project confirmation, invite, and recovery templates. The first verified signup at `/hall7_ipass` atomically claims the initial administrator role; later uninvited signups do not get ERP access. Configure invitations to use approved stakeholder test mailboxes.
5. Assign separate test staff for Sales entry, designated workflow review, Finance recording, Finance verification, KYC review, Administration issuance, and allocation. Publish workflow versions, set the offer and Finance workflows, and publish company-approved document text and explicit project allocation rules.
6. Set `HALL7_STAGING_URL` and `HALL7_STAGING_SUPABASE_URL` to the HTTPS origins, then run `npm run test:staging`. This checks readiness, project binding, and unauthenticated access denial. It does not write data.

## Stakeholder acceptance

- Register and assign a lead. Log contact and inspection, qualify, and convert the lead to a customer.
- Record the Sales quote and get approval. Generate an offer from company text, preview the populated fields, submit for approval, issue it, and download the issued PDF. Check Sales reflects the issued letter.
- Create and approve the Finance purchase with agreed price and schedule. Record a payment, attach evidence, and finalize from a separate authorized account after workflow approval. Download the receipt and confirm the official balance and Sales Payment stage.
- Configure a project allocation rule covering the intended acceptance case. Upload and independently review required KYC. Request allocation, approve where configured, and complete it. Check the inventory allocation, customer association, and administrative handover record.
- Verify that a portfolio reader cannot download KYC or access unauthorized balances. Try a premature document issue, duplicate allocation request, and duplicate payment reference with a changed amount. Check that the transactions are denied and the original records remain intact.
- Record the decisions, defects, and approved configuration with the stakeholder reviewers before promoting a release.
