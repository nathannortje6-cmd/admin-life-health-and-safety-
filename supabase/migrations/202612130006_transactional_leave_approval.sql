-- Transactional leave approval: annual leave approvals must reserve available accrued hours.
create or replace function public.review_company_leave_request(
 target_request_id uuid,
 target_status text
)
returns public.leave_requests
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare request_row public.leave_requests;
declare balance_row public.employee_leave_balances;
begin
 if target_status not in ('Approved','Declined') then
  raise exception 'A leave request can only be approved or declined.' using errcode='22023';
 end if;

 select * into request_row
 from public.leave_requests
 where id=target_request_id
 for update;

 if not found then
  raise exception 'Leave request not found.' using errcode='P0002';
 end if;
 if not public.is_company_admin(request_row.company_id) then
  raise exception 'Company HR administrator permission required.' using errcode='42501';
 end if;
 if request_row.status<>'Pending' then
  raise exception 'This leave request has already been reviewed.' using errcode='55000';
 end if;

 if target_status='Approved' and lower(request_row.leave_type)='annual' then
  select * into balance_row
  from public.employee_leave_balances
  where company_id=request_row.company_id and employee_id=request_row.employee_id
  for update;

  if not found then
   raise exception 'No annual leave balance exists for this employee. Record the employee leave accrual before approving annual leave.' using errcode='23514';
  end if;
  if balance_row.accrued_hours-balance_row.taken_hours < request_row.hours then
   raise exception 'Insufficient annual leave balance. Available: % hours; requested: % hours.', round(balance_row.accrued_hours-balance_row.taken_hours,2), request_row.hours using errcode='23514';
  end if;

  update public.employee_leave_balances
  set taken_hours=taken_hours+request_row.hours,updated_at=now()
  where company_id=request_row.company_id and employee_id=request_row.employee_id;
 end if;

 update public.leave_requests
 set status=target_status,reviewed_by=auth.uid(),reviewed_at=now()
 where id=target_request_id
 returning * into request_row;

 return request_row;
end;
$$;

revoke all on function public.review_company_leave_request(uuid,text) from public,anon;
grant execute on function public.review_company_leave_request(uuid,text) to authenticated;

-- Leave requests are created by company administrators and reviewed through the transaction above.
revoke update,delete on public.leave_requests from authenticated;
grant select,insert on public.leave_requests to authenticated;
