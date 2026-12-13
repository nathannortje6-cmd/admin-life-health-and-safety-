-- Safe aggregate dashboard counts for employee and read-only company roles.
create or replace function public.get_company_dashboard_summary(target_company_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=public,pg_temp
as $$
declare result jsonb;
begin
 if not public.is_active_company_member(target_company_id) then
  raise exception 'Active company membership required.' using errcode='42501';
 end if;
 select jsonb_build_object(
  'employees',(select count(*) from public.hr_employees where company_id=target_company_id),
  'open_safety',(select count(*) from public.workplace_records where company_id=target_company_id and record_type in ('Incident','Near miss','Hazard','Risk assessment','Safety inspection','Corrective action','IOD / COID accident','Occupational disease / exposure') and status<>'Closed')+(select count(*) from public.safety_corrective_actions where company_id=target_company_id and status<>'Closed'),
  'hr_records',(select count(*) from public.workplace_records where company_id=target_company_id and record_type not in ('Incident','Near miss','Hazard','Risk assessment','Safety inspection','Corrective action','Safety training','Toolbox talk','PPE issue','Occupational disease / exposure','IOD / COID accident')),
  'pending_leave',(select count(*) from public.leave_requests where company_id=target_company_id and status='Pending')
 ) into result;
 return result;
end;
$$;
revoke all on function public.get_company_dashboard_summary(uuid) from public,anon;
grant execute on function public.get_company_dashboard_summary(uuid) to authenticated;
