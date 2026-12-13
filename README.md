# Admin Life Health & Safety

An independent, multi-company HR and occupational health and safety platform. This repository has its own authentication, database schema, storage, deployment configuration and platform-owner controls. It does not connect to or import runtime services from any other application.

## Local setup

1. Install Node.js 20 or newer.
2. Run `npm install`.
3. The dedicated Admin Life Health & Safety Supabase URL and publishable key are configured in `src/lib/supabase.ts`; no Vercel environment variables are required for this setup.
4. Apply all migrations in `supabase/migrations/` in filename order (001 through 009) to this project's dedicated Supabase project. Then run `supabase/VERIFY-SETUP.sql` in the SQL editor and confirm it returns PASS.
5. Run `npm run dev`.

## Platform owner setup

Create and verify your owner account through the normal email sign-up flow. Then, using the Supabase SQL editor as the project database administrator, insert that account's UUID into `public.platform_owners`. The platform-owner panel checks this server-side table; a browser setting or email address alone cannot grant platform-owner privileges.

## Security

Use a dedicated Supabase project. Never reuse another product's project URL, API keys, service-role key, database, storage bucket or authentication users. Configure email verification and SMTP in this project's Supabase Auth settings. Apply every included RLS migration before accepting real company data.

## Current feature foundation

- Email/password sign-up, sign-in and password recovery.
- Company workspace creation and database-enforced company separation.
- Employee directory and employment lifecycle event history.
- HR and workplace registers for recruitment, onboarding, discipline, dismissal, incidents, hazards, risk assessments, inspections, training and corrective actions.
- Leave requests and an idempotent annual-leave accrual ledger.
- Platform-owner company controls, subscription-plan fields, membership-role controls and audit history.

This is the first working foundation, not a production launch sign-off. Private PDF/PNG evidence storage, structured 1–25 risk scoring and corrective-action ownership/status tracking are included in migration 005 and the workspace UI. Employee leave self-service and its least-privilege RLS policies are included in migration 007; an employee account must be linked to an employee record using the same verified email address. Email-bound, one-time company invitation links, company-level role management, member removal and invitation revocation are included in migration 008. A privacy-safe aggregate dashboard RPC is included in migration 009 for employee and read-only roles. Invitation links are created in the app and must currently be shared manually; automated invitation email delivery, employee-facing onboarding, notification delivery, live subscription billing, malware scanning and full end-to-end security testing still require implementation or verification. Do not use the platform for live employee records until all migrations have been applied and security testing has passed.
