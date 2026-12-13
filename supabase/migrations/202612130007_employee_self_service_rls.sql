-- Role-aware employee self-service and least-privilege reads.
-- Employee accounts are linked to their own employee row by verified login email
-- within the company membership; no cross-company lookup is possible.

create or replace function public.is_company_employee(target_company_id uuid,target_employee_id uuid)
returns boolean
language sql
stable
security definer
set search_path=public,auth,pg_temp
as $$
 select exists(
  select 1
  from public.company_memberships m
  join public.companies c on c.id=m.company_id
  join public.hr_employees e on e.company_id=m.company_id
  join auth.users u on u.id=m.user_id
  where m.company_id=target_company_id
    and m.user_id=auth.uid()
    and m.role='employee'
    and c.status='active'
    and e.id=target_employee_id
    and e.email is not null
    and e.id=(select matched.id from public.hr_employees matched where matched.company_id=target_company_id and matched.email is not null and lower(trim(matched.email))=lower(trim(u.email)) order by matched.created_at asc limit 1)
 );
$$;

create or replace function public.get_my_company_employee_id(target_company_id uuid)
returns uuid
language plpgsql
stable
security definer
set search_path=public,auth,pg_temp
as $$
declare result_id uuid;
begin
 if not exists(
  select 1 from public.company_memberships m
  join public.companies c on c.id=m.company_id
  where m.company_id=target_company_id and m.user_id=auth.uid()
    and m.role='employee' and c.status='active'
 ) then
  raise exception 'Employee membership is required.' using errcode='42501';
 end if;
 select e.id into result_id
 from public.hr_employees e
 join auth.users u on u.id=auth.uid()
 where e.company_id=target_company_id
   and e.email is not null
   and lower(trim(e.email))=lower(trim(u.email))
 order by e.created_at asc
 limit 1;
 return result_id;
end;
$$;

revoke all on function public.is_company_employee(uuid,uuid) from public,anon;
revoke all on function public.get_my_company_employee_id(uuid) from public,anon;
grant execute on function public.is_company_employee(uuid,uuid) to authenticated;
grant execute on function public.get_my_company_employee_id(uuid) to authenticated;

-- Employee accounts may see only their own personnel row. Managers/admins retain company-wide access.
drop policy if exists "Company members read employees" on public.hr_employees;
create policy "Company admins read all employees" on public.hr_employees
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own employee profile" on public.hr_employees
 for select to authenticated using(public.is_company_employee(company_id,id));

-- Employment history is private to HR admins and the employee concerned.
drop policy if exists "Company admins read lifecycle events" on public.hr_employee_lifecycle_events;
create policy "Company admins read all lifecycle events" on public.hr_employee_lifecycle_events
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own lifecycle events" on public.hr_employee_lifecycle_events
 for select to authenticated using(public.is_company_employee(company_id,employee_id));

-- Leave requests are visible to HR admins and to the employee who submitted them.
drop policy if exists "Company members read leave requests" on public.leave_requests;
create policy "Company admins read all leave requests" on public.leave_requests
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own leave requests" on public.leave_requests
 for select to authenticated using(public.is_company_employee(company_id,employee_id));
create policy "Employees submit own leave requests" on public.leave_requests
 for insert to authenticated
 with check(public.is_company_employee(company_id,employee_id) and status='Pending' and reviewed_by is null and reviewed_at is null);

-- Leave balances are not visible across the employee population.
drop policy if exists "Company admins read leave balances" on public.employee_leave_balances;
create policy "Company admins read all leave balances" on public.employee_leave_balances
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own leave balance" on public.employee_leave_balances
 for select to authenticated using(public.is_company_employee(company_id,employee_id));

-- Employee accounts may read only their own training/PPE records. Admins retain full company visibility.
drop policy if exists "Company admins read training sessions" on public.safety_training_sessions;
create policy "Company members read training sessions" on public.safety_training_sessions
 for select to authenticated using(public.is_active_company_member(company_id));
drop policy if exists "Company admins read training attendance" on public.safety_training_attendance;
create policy "Company admins read all training attendance" on public.safety_training_attendance
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own training attendance" on public.safety_training_attendance
 for select to authenticated using(public.is_company_employee(company_id,employee_id));
drop policy if exists "Company admins read PPE issues" on public.safety_ppe_issues;
create policy "Company admins read all PPE issues" on public.safety_ppe_issues
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own PPE issues" on public.safety_ppe_issues
 for select to authenticated using(public.is_company_employee(company_id,employee_id));

-- The existing admin FOR ALL policy still governs HR approvals and changes.

-- Restrict general workplace records to HR admins and the employee involved.
drop policy if exists "Company members read workplace records" on public.workplace_records;
create policy "Company admins read all workplace records" on public.workplace_records
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own workplace records" on public.workplace_records
 for select to authenticated using(employee_id is not null and public.is_company_employee(company_id,employee_id));

-- Risk and corrective-action registers are management records, not a company-wide directory.
drop policy if exists "Company members read risk assessments" on public.safety_risk_assessments;
create policy "Company admins read risk assessments" on public.safety_risk_assessments
 for select to authenticated using(public.is_company_admin(company_id));
drop policy if exists "Company members read corrective actions" on public.safety_corrective_actions;
create policy "Company admins read corrective actions" on public.safety_corrective_actions
 for select to authenticated using(public.is_company_admin(company_id));

-- Evidence metadata and objects are visible to admins and, where explicitly linked, the employee concerned.
drop policy if exists "Company members read evidence metadata" on public.company_evidence_files;
create policy "Company admins read evidence metadata" on public.company_evidence_files
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own evidence metadata" on public.company_evidence_files
 for select to authenticated using(employee_id is not null and public.is_company_employee(company_id,employee_id));

drop policy if exists "Company members read evidence" on storage.objects;
create policy "Company admins read evidence" on storage.objects
 for select to authenticated using(
  bucket_id='company-evidence'
  and public.is_company_admin(((storage.foldername(name))[1])::uuid)
 );
create policy "Employees read linked evidence" on storage.objects
 for select to authenticated using(
  bucket_id='company-evidence'
  and exists(
   select 1 from public.company_evidence_files f
   where f.object_path=name and f.employee_id is not null
     and public.is_company_employee(f.company_id,f.employee_id)
  )
 );

-- Leave accrual history follows the same employee-only visibility boundary.
drop policy if exists "Company admins read leave accruals" on public.employee_leave_accruals;
create policy "Company admins read all leave accruals" on public.employee_leave_accruals
 for select to authenticated using(public.is_company_admin(company_id));
create policy "Employees read own leave accruals" on public.employee_leave_accruals
 for select to authenticated using(public.is_company_employee(company_id,employee_id));
