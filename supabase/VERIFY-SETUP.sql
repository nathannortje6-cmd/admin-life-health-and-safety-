-- Run after applying migrations 001–010 in the dedicated People & Safety project.
-- This script is read-only and does not create or change application data.

do $$
declare missing text[];
begin
 select array_agg(required.name) into missing
 from (values
  ('companies'),('company_memberships'),('platform_owners'),('hr_employees'),
  ('workplace_records'),('leave_requests'),('hr_employee_lifecycle_events'),
  ('employee_leave_balances'),('employee_leave_accruals'),('safety_training_sessions'),
  ('safety_training_attendance'),('safety_ppe_issues'),('safety_risk_assessments'),
  ('safety_corrective_actions'),('company_evidence_files'),('company_invitations'),('evidence_upload_events')
 ) as required(name)
 where to_regclass('public.'||required.name) is null;
 if missing is not null then raise exception 'Missing application tables: %',array_to_string(missing,', '); end if;

 select array_agg(t.relname) into missing
 from pg_class t join pg_namespace n on n.oid=t.relnamespace
 where n.nspname='public' and t.relname in (
  'companies','company_memberships','platform_owners','hr_employees','workplace_records',
  'leave_requests','hr_employee_lifecycle_events','employee_leave_balances',
  'employee_leave_accruals','safety_training_sessions','safety_training_attendance',
  'safety_ppe_issues','safety_risk_assessments','safety_corrective_actions','company_evidence_files','company_invitations','evidence_upload_events'
 ) and not t.relrowsecurity;
 if missing is not null then raise exception 'RLS is not enabled on: %',array_to_string(missing,', '); end if;

 if to_regprocedure('public.reserve_evidence_upload(uuid)') is null then
  raise exception 'Evidence upload rate-limit function is missing. Apply migration 010.';
 end if;

 if to_regprocedure('public.get_company_dashboard_summary(uuid)') is null then
  raise exception 'Company dashboard summary function is missing. Apply migration 009.';
 end if;

 if to_regprocedure('public.get_my_company_employee_id(uuid)') is null or to_regprocedure('public.is_company_employee(uuid,uuid)') is null then
  raise exception 'Employee self-service security functions are missing. Apply migration 007.';
 end if;

 if to_regprocedure('public.create_company_invitation(uuid,text,text)') is null or to_regprocedure('public.accept_company_invitation(text)') is null or to_regprocedure('public.company_list_members(uuid)') is null or to_regprocedure('public.company_list_invitations(uuid)') is null or to_regprocedure('public.company_set_member_role(uuid,text)') is null or to_regprocedure('public.company_remove_member(uuid)') is null or to_regprocedure('public.company_revoke_invitation(uuid)') is null then
  raise exception 'Company invitation functions are missing. Apply migration 008.';
 end if;

 if not exists(select 1 from pg_policies where schemaname='public' and tablename='company_invitations' and policyname='Company admins read invitations') then
  raise exception 'Company invitation read policy is missing.';
 end if;

 if not exists(select 1 from storage.buckets where id='company-evidence' and public=false and file_size_limit=10485760) then
  raise exception 'Private company-evidence bucket is missing or has an unexpected size limit.';
 end if;
 if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='Company admins upload evidence') then
  raise exception 'Evidence upload policy is missing.';
 end if;
 if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='Company admins read evidence') then
  raise exception 'Evidence read policy is missing.';
 end if;
end $$;

select 'PASS' as result,'All required tables have RLS and the private evidence bucket/policies are present.' as detail;

-- Review all public application policies and confirm there are no unexpected broad policies.
select schemaname,tablename,policyname,cmd,roles,qual,with_check
from pg_policies
where schemaname in ('public','storage')
 and (tablename in ('companies','company_memberships','hr_employees','workplace_records',
 'leave_requests','hr_employee_lifecycle_events','employee_leave_balances','employee_leave_accruals',
 'safety_training_sessions','safety_training_attendance','safety_ppe_issues','safety_risk_assessments',
 'safety_corrective_actions','company_evidence_files','safety_training_attendance','objects'))
order by schemaname,tablename,policyname;

-- Provision the platform owner only after they have registered and verified their email:
-- insert into public.platform_owners(user_id)
-- select id from auth.users where lower(email)=lower('YOUR-OWNER-EMAIL')
-- on conflict(user_id) do nothing;
