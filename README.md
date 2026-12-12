# People & Safety Workspace

An independent, multi-company HR and occupational health and safety platform. This repository has its own authentication, database schema, storage, deployment configuration and platform-owner controls. It does not connect to or import runtime services from any other application.

## Local setup

1. Install Node.js 20 or newer.
2. Run `npm install`.
3. Copy `.env.example` to `.env.local` and set this project's own Supabase URL and publishable key.
4. Apply `supabase/migrations/202612130001_initial_platform.sql` to this project's dedicated Supabase project.
5. Run `npm run dev`.

## Platform owner setup

Create and verify your owner account through the normal email sign-up flow. Then, using the Supabase SQL editor as the project database administrator, insert that account's UUID into `public.platform_owners`. The platform-owner panel checks this server-side table; a browser setting or email address alone cannot grant platform-owner privileges.

## Security

Use a dedicated Supabase project. Never reuse another product's project URL, API keys, service-role key, database, storage bucket or authentication users. Configure email verification and SMTP in this project's Supabase Auth settings. Apply the included RLS migration before accepting real company data.
