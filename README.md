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

The application is maintained on the separate `main-2.0-not-approved` branch until the owner explicitly approves promotion. A successful CI build verifies TypeScript compilation and the Vite production bundle only; it does not verify live Supabase behavior, RLS, email delivery, billing, or browser/device workflows. Before production use: apply migrations 001–010 in order to the dedicated Supabase project; run `supabase/VERIFY-SETUP.sql` and confirm `PASS`; manually execute the acceptance checks below using test accounts from at least two separate companies; configure Auth email/SMTP and allowed redirect URLs; and verify backup/restore procedures. Do not enter real employee records until these checks pass.

## Production acceptance checks

1. **Company isolation:** create two test companies and confirm each administrator, manager, employee and viewer can only access the records and files permitted for their own company and role. Attempt direct table/API access as well as normal UI navigation.
2. **Account lifecycle:** verify email confirmation, sign-in, sign-out, password reset, password update and expired/invalid invitation behavior. Confirm invitation links are single-use, email-bound and expire after seven days.
3. **Roles:** verify employee accounts can access only their own profile, linked evidence and leave records; viewers remain read-only; company admins cannot grant or alter platform-owner/admin privileges.
4. **HR:** create and edit an employee, record onboarding and offboarding events, verify checklists persist, and confirm offboarding updates employment status without deleting historical records.
5. **Leave:** submit, decline and approve leave requests; test insufficient annual balance and duplicate accrual period handling; verify balances update transactionally.
6. **Safety:** create incidents, risk assessments, inspections, corrective actions, training and PPE records; verify failed inspection actions, due/overdue reminders, status updates and evidence links.
7. **Evidence:** test PDF/PNG uploads, reject other formats and files over 10 MB, verify the upload rate limit, ensure private signed links expire, and confirm employee accounts cannot access another employee's files.
8. **Responsive use:** complete the main workflows on current desktop and mobile browsers, including keyboard navigation, narrow screens, file upload and date inputs.

Automated invitation email delivery, notification delivery and live subscription billing require provider configuration/integration and are not represented as complete. Malware scanning is deliberately deferred until final launch as previously requested. These are release gates, not features that a green frontend build can certify.
