# Independent architecture boundary

This repository is a separate product. It must never import source files, runtime modules, authentication users, database tables, API keys, storage buckets, environment variables, deployment secrets, or live services from any other application.

## Required isolation
- Provision a dedicated Supabase project for this product.
- Configure this product's own Supabase Auth email templates, SMTP provider, redirect URLs and password-reset URLs.
- Use only this repository's VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY.
- Keep the service-role key exclusively in server-side secret storage; never expose it to Vite.
- Use separate storage buckets and private policies for employee evidence and documents.
- Configure this repository as a separate Vercel project and domain.
- Do not use cross-project database foreign keys, shared auth, shared browser storage, or shared API clients.

## Platform owner
Platform owner access is based on the protected public.platform_owners table. A database administrator provisions the owner after email verification. The frontend only renders the panel after calling is_platform_owner(); every privileged operation independently checks the same database-side allowlist. Never grant ownership from signup metadata, a browser email comparison, or local storage.

## Current implementation scope
The first foundation commit includes email/password authentication UI, company creation on registration, tenant memberships, tenant-isolated HR employee records, workplace registers, leave requests, company administration and a database-verified platform-owner panel. Further releases should add role/permission administration, employee self-service, leave accrual ledgers, secure file archive uploads, incident workflows, inspection checklists, risk matrix, training matrices, COID tracking, audit exports, billing and subscriptions.
