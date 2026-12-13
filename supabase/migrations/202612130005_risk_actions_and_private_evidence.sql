-- Structured occupational risk assessments, corrective actions and immutable evidence.
-- Apply only to the dedicated People & Safety Supabase project.

create table if not exists public.safety_risk_assessments (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 workplace_record_id uuid references public.workplace_records(id) on delete set null,
 assessment_ref text,
 activity_or_area text not null,
 hazard text not null,
 potential_harm text not null,
 persons_at_risk text not null default '',
 existing_controls text not null default '',
 likelihood integer not null check(likelihood between 1 and 5),
 severity integer not null check(severity between 1 and 5),
 risk_score integer generated always as (likelihood * severity) stored,
 additional_controls text not null default '',
 residual_likelihood integer check(residual_likelihood between 1 and 5),
 residual_severity integer check(residual_severity between 1 and 5),
 review_date date,
 assessor text not null,
 status text not null default 'Open' check(status in ('Open','In review','Approved','Archived')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists safety_risk_company_idx on public.safety_risk_assessments(company_id,created_at desc);

create table if not exists public.safety_corrective_actions (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 workplace_record_id uuid references public.workplace_records(id) on delete set null,
 risk_assessment_id uuid references public.safety_risk_assessments(id) on delete set null,
 action_title text not null,
 action_detail text not null default '',
 responsible_person text not null,
 due_date date not null,
 priority text not null default 'Medium' check(priority in ('Low','Medium','High','Critical')),
 status text not null default 'Open' check(status in ('Open','In progress','Awaiting verification','Closed','Overdue')),
 completion_notes text,
 completed_at timestamptz,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists safety_actions_company_due_idx on public.safety_corrective_actions(company_id,due_date,status);

create table if not exists public.company_evidence_files (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid references public.hr_employees(id) on delete set null,
 workplace_record_id uuid references public.workplace_records(id) on delete set null,
 object_path text not null unique,
 original_name text not null,
 mime_type text not null check(mime_type in ('application/pdf','image/png')),
 file_size bigint not null check(file_size between 1 and 10485760),
 category text not null,
 notes text not null default '',
 uploaded_by uuid references auth.users(id) on delete set null,
 uploaded_at timestamptz not null default now()
);
create index if not exists company_evidence_company_idx on public.company_evidence_files(company_id,uploaded_at desc);

alter table public.safety_risk_assessments enable row level security;
alter table public.safety_corrective_actions enable row level security;
alter table public.company_evidence_files enable row level security;

create policy "Company members read risk assessments" on public.safety_risk_assessments for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins manage risk assessments" on public.safety_risk_assessments for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));
create policy "Company members read corrective actions" on public.safety_corrective_actions for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins manage corrective actions" on public.safety_corrective_actions for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));
create policy "Company members read evidence metadata" on public.company_evidence_files for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins add evidence metadata" on public.company_evidence_files for insert to authenticated with check(public.is_company_admin(company_id) and uploaded_by=auth.uid());
revoke update,delete on public.company_evidence_files from authenticated;
grant select,insert on public.company_evidence_files to authenticated;
grant select,insert,update,delete on public.safety_risk_assessments,public.safety_corrective_actions to authenticated;

-- Private evidence bucket: PDF/PNG only, maximum 10 MiB per object.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('company-evidence','company-evidence',false,10485760,array['application/pdf','image/png'])
on conflict(id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['application/pdf','image/png'];

create policy "Company admins upload evidence" on storage.objects
for insert to authenticated
with check (
 bucket_id='company-evidence'
 and public.is_company_admin(((storage.foldername(name))[1])::uuid)
 and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 and lower(storage.extension(name)) in ('pdf','png')
);
create policy "Company members read evidence" on storage.objects
for select to authenticated
using (
 bucket_id='company-evidence'
 and public.is_active_company_member(((storage.foldername(name))[1])::uuid)
);
-- Deliberately no UPDATE or DELETE policy: uploaded evidence is immutable.
