-- Dedicated schema for this application. Apply only to its own Supabase project.
create extension if not exists pgcrypto;

create table if not exists public.companies(
 id uuid primary key default gen_random_uuid(),
 name text not null check(length(trim(name)) between 2 and 160),
 status text not null default 'active' check(status in ('active','suspended')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.company_memberships(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'admin' check(role in ('admin','manager','employee','viewer')),
 created_at timestamptz not null default now(),
 unique(company_id,user_id)
);
create index if not exists company_memberships_user_idx on public.company_memberships(user_id);
create index if not exists company_memberships_company_idx on public.company_memberships(company_id);

-- Platform owners are provisioned only by the database project administrator.
-- No authenticated client receives INSERT/UPDATE/DELETE rights on this table.
create table if not exists public.platform_owners(
 user_id uuid primary key references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 granted_by text not null default 'database-administrator'
);
create table if not exists public.platform_audit_events(
 id uuid primary key default gen_random_uuid(),
 actor_user_id uuid references auth.users(id) on delete set null,
 action text not null,
 target_company_id uuid references public.companies(id) on delete set null,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);

create table if not exists public.hr_employees(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_number text,
 first_name text not null,
 last_name text not null,
 email text,
 job_title text,
 department text,
 employment_status text not null default 'Active' check(employment_status in ('Active','On leave','Suspended','Terminated')),
 start_date date,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(company_id,employee_number)
);
create index if not exists hr_employees_company_idx on public.hr_employees(company_id);

create table if not exists public.workplace_records(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 record_type text not null,
 title text not null check(length(trim(title)) between 2 and 240),
 description text,
 status text not null default 'Open' check(status in ('Open','In progress','Closed','Archived')),
 severity text check(severity is null or severity in ('Low','Medium','High','Critical')),
 due_date date,
 employee_id uuid references public.hr_employees(id) on delete set null,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists workplace_records_company_date_idx on public.workplace_records(company_id,created_at desc);
create index if not exists workplace_records_company_status_idx on public.workplace_records(company_id,status);

create table if not exists public.leave_requests(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 leave_type text not null,
 start_date date not null,
 end_date date not null,
 hours numeric(8,2) not null check(hours>0 and hours<=1000),
 reason text,
 status text not null default 'Pending' check(status in ('Pending','Approved','Declined','Cancelled')),
 reviewed_by uuid references auth.users(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 check(end_date>=start_date)
);
create index if not exists leave_requests_company_idx on public.leave_requests(company_id,created_at desc);

create or replace function public.is_platform_owner()
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.platform_owners where user_id=auth.uid()); $$;

create or replace function public.is_active_company_member(target_company_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.company_memberships m join public.companies c on c.id=m.company_id where m.company_id=target_company_id and m.user_id=auth.uid() and c.status='active'); $$;

create or replace function public.is_company_admin(target_company_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.company_memberships m join public.companies c on c.id=m.company_id where m.company_id=target_company_id and m.user_id=auth.uid() and m.role in ('admin','manager') and c.status='active'); $$;

create or replace function public.create_initial_company_for_user()
returns trigger language plpgsql security definer set search_path=public,auth,pg_temp
as $$
declare company_label text;
declare created_company_id uuid;
begin
 company_label:=nullif(trim(coalesce(new.raw_user_meta_data->>'company_name','')),'');
 if company_label is null then return new; end if;
 insert into public.companies(name) values(company_label) returning id into created_company_id;
 insert into public.company_memberships(company_id,user_id,role) values(created_company_id,new.id,'admin');
 return new;
end; $$;

drop trigger if exists on_auth_user_create_company on auth.users;
create trigger on_auth_user_create_company after insert on auth.users
for each row execute function public.create_initial_company_for_user();

create or replace function public.platform_list_companies()
returns table(id uuid,name text,status text,created_at timestamptz)
language plpgsql stable security definer set search_path=public,pg_temp
as $$
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 return query select c.id,c.name,c.status,c.created_at from public.companies c order by c.created_at desc;
end; $$;

create or replace function public.platform_set_company_status(target_company_id uuid,target_status text)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 if target_status not in ('active','suspended') then raise exception 'Invalid company status.'; end if;
 update public.companies set status=target_status,updated_at=now() where id=target_company_id;
 if not found then raise exception 'Company not found.'; end if;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'company_status_changed',target_company_id,jsonb_build_object('status',target_status));
end; $$;

alter table public.companies enable row level security;
alter table public.company_memberships enable row level security;
alter table public.platform_owners enable row level security;
alter table public.platform_audit_events enable row level security;
alter table public.hr_employees enable row level security;
alter table public.workplace_records enable row level security;
alter table public.leave_requests enable row level security;

drop policy if exists "Members read active company" on public.companies;
create policy "Members read active company" on public.companies for select to authenticated using(public.is_active_company_member(id));
drop policy if exists "Users read own memberships" on public.company_memberships;
create policy "Users read own memberships" on public.company_memberships for select to authenticated using(user_id=auth.uid() or public.is_company_admin(company_id));
drop policy if exists "Platform owners read own owner record" on public.platform_owners;
create policy "Platform owners read own owner record" on public.platform_owners for select to authenticated using(user_id=auth.uid());
drop policy if exists "Platform owners read audit events" on public.platform_audit_events;
create policy "Platform owners read audit events" on public.platform_audit_events for select to authenticated using(public.is_platform_owner());

drop policy if exists "Company members read employees" on public.hr_employees;
create policy "Company members read employees" on public.hr_employees for select to authenticated using(public.is_active_company_member(company_id));
drop policy if exists "Company admins manage employees" on public.hr_employees;
create policy "Company admins manage employees" on public.hr_employees for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));

drop policy if exists "Company members read workplace records" on public.workplace_records;
create policy "Company members read workplace records" on public.workplace_records for select to authenticated using(public.is_active_company_member(company_id));
drop policy if exists "Company admins manage workplace records" on public.workplace_records;
create policy "Company admins manage workplace records" on public.workplace_records for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));

drop policy if exists "Company members read leave requests" on public.leave_requests;
create policy "Company members read leave requests" on public.leave_requests for select to authenticated using(public.is_active_company_member(company_id));
drop policy if exists "Company admins manage leave requests" on public.leave_requests;
create policy "Company admins manage leave requests" on public.leave_requests for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));

revoke all on public.platform_owners from anon,authenticated;
grant select on public.platform_owners to authenticated;
revoke all on public.platform_audit_events from anon,authenticated;
grant select on public.platform_audit_events to authenticated;
grant select on public.companies,public.company_memberships to authenticated;
grant select,insert,update,delete on public.hr_employees,public.workplace_records,public.leave_requests to authenticated;
revoke all on function public.is_platform_owner() from public,anon;
revoke all on function public.is_active_company_member(uuid) from public,anon;
revoke all on function public.is_company_admin(uuid) from public,anon;
revoke all on function public.platform_list_companies() from public,anon;
revoke all on function public.platform_set_company_status(uuid,text) from public,anon;
grant execute on function public.is_platform_owner() to authenticated;
grant execute on function public.is_active_company_member(uuid) to authenticated;
grant execute on function public.is_company_admin(uuid) to authenticated;
grant execute on function public.platform_list_companies() to authenticated;
grant execute on function public.platform_set_company_status(uuid,text) to authenticated;

-- IMPORTANT: after the owner has registered and verified their email, run:
-- insert into public.platform_owners(user_id)
-- select id from auth.users where lower(email)=lower('YOUR-OWNER-EMAIL')
-- on conflict(user_id) do nothing;
-- Do this in the Supabase SQL editor as the project database administrator.
