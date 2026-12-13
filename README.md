# Admin Life Health & Safety

An independent, multi-company HR and occupational health and safety platform. This repository has its own authentication, database schema, storage, deployment configuration and platform-owner controls. It does not connect to or import runtime services from any other application.

## Local setup

1. Install Node.js 20 or newer.
2. Run `npm install`.
3. The dedicated Admin Life Health & Safety Supabase URL and publishable key are configured in `src/lib/supabase.ts`; no Vercel environment variables are required for this setup.
4. Apply all migrations in `supabase/migrations/` in filename order (001 through 010) to this project's dedicated Supabase project. Then run `supabase/VERIFY-SETUP.sql` in the SQL editor and confirm it returns PASS.
5. Run `npm run dev`.

## Platform owner setup

Create and verify your owner account through the normal email sign-up flow. Then, using the Supabase SQL editor as the project database administrator, insert that account's UUID into `public.platform_owners`. The platform-owner panel checks this server-side table; a browser setting or email address alone cannot grant platform-owner privileges.

## Security

Use a dedicated Supabase project. Never reuse another product's project URL, API keys, service-role key, database, storage bucket or authentication users. Configure email verification and SMTP in this project's Supabase Auth settings. Apply every included RLS migration before accepting real company data.

## Current feature foundation

- Email/password authentication, email verification and password recovery.
- Dedicated multi-company workspaces with database-enforced tenant isolation.
- Company roles for administrators, managers, employees and read-only viewers.
- Email-bound, one-time invitation links; team role changes; member access removal; invitation revocation.
- Employee directory with employment details, onboarding/offboarding checklists and append-only lifecycle history.
- Employee leave self-service, annual-leave accrual tracking, transactional approval checks and a monthly leave calendar.
- Health & Safety incident investigations, hazard and incident registers, 1–25 initial/residual risk scoring, risk review status, workplace inspection checklists, training attendance/competency, PPE issue history and corrective-action close-out notes.
- Automatic corrective actions from failed inspection checks, plus a compliance reminder centre for due and overdue training, PPE, actions, risk reviews and probation reviews.
- Private, immutable PDF/PNG evidence storage; South African statutory forms and guidance; editable HR, leave and safety templates.
- Platform-owner company controls and privacy-safe aggregate dashboards for restricted roles.

The application code and CI build are being prepared on the separate `main-2.0-not-approved` branch. This is not production sign-off. The database migrations 001–009 still need to be applied to the dedicated Supabase project and the included verification script must return PASS. Automated invitation email delivery, notification delivery, live subscription billing, malware scanning (deliberately deferred until final launch) and end-to-end security testing remain outstanding. Do not use live employee records until the migrations have been applied and the security checks have passed.
