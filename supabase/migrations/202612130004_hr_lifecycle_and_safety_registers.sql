-- HR lifecycle, statutory leave tracking and structured safety evidence registers.
alter table public.hr_employees add column if not exists phone text;
alter table public.hr_employees add column if not exists employment_type text;
alter table public.hr_employees add column if not exists contract_type text;
alter table public.hr_employees add column if not exists probation_end_date date;
alter table public.hr_employees add column if not exists termination_date date;
alter table public.hr_employees add column if not exists work_location text;
alter table public.hr_employees add column if not exists supervisor text;
alter table public.hr_employees add column if not exists next_performance_review date;
alter table public.workplace_records add column if not exists metadata jsonb not null default '{}'::jsonb;
alter table public.workplace_records add column if not exists closed_at timestamptz;
alter table public.workplace_records add column if not exists closed_by uuid references auth.users(id) on delete set null;

create table if not exists public.hr_employee_lifecycle_events(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 event_type text not null check(event_type in ('onboarding','probation_review','contract_change','performance_review','grievance','disciplinary','warning','resignation','termination','offboarding')),
 event_date date not null,
 effective_date date,
 title text not null,
 details text not null default '',
 checklist jsonb not null default '[]'::jsonb,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create index if not exists hr_lifecycle_company_employee_idx on public.hr_employee_lifecycle_events(company_id,employee_id,event_date desc);

create table if not exists public.employee_leave_balances(
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 accrued_hours numeric(12,2) not null default 0 check(accrued_hours>=0),
 taken_hours numeric(12,2) not null default 0 check(taken_hours>=0),
 updated_at timestamptz not null default now(),
 primary key(company_id,employee_id),
 check(taken_hours<=accrued_hours)
);
create table if not exists public.employee_leave_accruals(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 period_key text not null,
 ordinary_hours_worked numeric(10,2) not null check(ordinary_hours_worked>0 and ordinary_hours_worked<=400),
 accrued_hours numeric(10,4) not null check(accrued_hours>0),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 unique(company_id,employee_id,period_key)
);

create table if not exists public.safety_training_sessions(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 topic text not null,
 provider text,
 trainer text,
 training_date date not null,
 expiry_date date,
 competency_required boolean not null default false,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create table if not exists public.safety_training_attendance(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 session_id uuid not null references public.safety_training_sessions(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 attended boolean not null default true,
 competency_result text,
 certificate_reference text,
 unique(session_id,employee_id)
);
create table if not exists public.safety_ppe_issues(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 employee_id uuid not null references public.hr_employees(id) on delete cascade,
 item_name text not null,
 quantity numeric(10,2) not null default 1 check(quantity>0),
 issued_date date not null,
 replacement_due date,
 condition_on_issue text,
 acknowledgement text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);

alter table public.hr_employee_lifecycle_events enable row level security;
alter table public.employee_leave_balances enable row level security;
alter table public.employee_leave_accruals enable row level security;
alter table public.safety_training_sessions enable row level security;
alter table public.safety_training_attendance enable row level security;
alter table public.safety_ppe_issues enable row level security;

create policy "Company admins read lifecycle events" on public.hr_employee_lifecycle_events for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins append lifecycle events" on public.hr_employee_lifecycle_events for insert to authenticated with check(public.is_company_admin(company_id));
create policy "Company admins read leave balances" on public.employee_leave_balances for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins read leave accruals" on public.employee_leave_accruals for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins read training sessions" on public.safety_training_sessions for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins manage training sessions" on public.safety_training_sessions for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));
create policy "Company admins read training attendance" on public.safety_training_attendance for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins manage training attendance" on public.safety_training_attendance for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));
create policy "Company admins read PPE issues" on public.safety_ppe_issues for select to authenticated using(public.is_active_company_member(company_id));
create policy "Company admins manage PPE issues" on public.safety_ppe_issues for all to authenticated using(public.is_company_admin(company_id)) with check(public.is_company_admin(company_id));

create or replace function public.accrue_employee_leave_hours(target_company_id uuid,target_employee_id uuid,target_period_key text,target_ordinary_hours numeric)
returns public.employee_leave_balances
language plpgsql security definer set search_path=public,pg_temp
as $$
declare result public.employee_leave_balances; previous public.employee_leave_accruals; addition numeric(10,4);
begin
 if not public.is_company_admin(target_company_id) then raise exception 'Company HR administrator permission required.' using errcode='42501'; end if;
 if nullif(trim(target_period_key),'') is null or target_ordinary_hours is null or target_ordinary_hours<=0 or target_ordinary_hours>400 then raise exception 'Enter a unique period key and ordinary hours between 0 and 400.'; end if;
 if not exists(select 1 from public.hr_employees where id=target_employee_id and company_id=target_company_id and employment_status='Active') then raise exception 'Only active employees can accrue leave.'; end if;
 select * into previous from public.employee_leave_accruals where company_id=target_company_id and employee_id=target_employee_id and period_key=trim(target_period_key);
 if found then
  if previous.ordinary_hours_worked<>target_ordinary_hours then raise exception 'This period has already been recorded with different hours.'; end if;
  select * into result from public.employee_leave_balances where company_id=target_company_id and employee_id=target_employee_id;
  return result;
 end if;
 addition:=round(target_ordinary_hours/17.0,4);
 insert into public.employee_leave_accruals(company_id,employee_id,period_key,ordinary_hours_worked,accrued_hours,created_by)
 values(target_company_id,target_employee_id,trim(target_period_key),target_ordinary_hours,addition,auth.uid());
 insert into public.employee_leave_balances(company_id,employee_id,accrued_hours,taken_hours)
 values(target_company_id,target_employee_id,addition,0)
 on conflict(company_id,employee_id) do update set accrued_hours=employee_leave_balances.accrued_hours+excluded.accrued_hours,updated_at=now()
 returning * into result;
 return result;
end; $$;
revoke all on function public.accrue_employee_leave_hours(uuid,uuid,text,numeric) from public,anon;
grant execute on function public.accrue_employee_leave_hours(uuid,uuid,text,numeric) to authenticated;

-- Lifecycle and accrual rows are append-only: no client UPDATE/DELETE grants are provided.
revoke update,delete on public.hr_employee_lifecycle_events from authenticated;
revoke insert,update,delete on public.employee_leave_accruals from authenticated;
revoke insert,update,delete on public.employee_leave_balances from authenticated;
