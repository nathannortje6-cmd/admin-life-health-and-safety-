-- Platform-owner management extensions. All cross-tenant functions check the protected owner allowlist.
alter table public.companies add column if not exists plan text not null default 'starter' check(plan in ('starter','professional','enterprise'));
alter table public.companies add column if not exists subscription_status text not null default 'trial' check(subscription_status in ('trial','active','past_due','cancelled'));

create or replace function public.platform_list_users()
returns table(membership_id uuid,company_id uuid,company_name text,user_id uuid,user_email text,role text,joined_at timestamptz)
language plpgsql stable security definer set search_path=public,auth,pg_temp
as $$
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 return query
 select m.id,m.company_id,c.name,m.user_id,u.email::text,m.role,m.created_at
 from public.company_memberships m
 join public.companies c on c.id=m.company_id
 join auth.users u on u.id=m.user_id
 order by m.created_at desc;
end; $$;

create or replace function public.platform_set_member_role(target_membership_id uuid,target_role text)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare target_company uuid; target_user uuid;
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 if target_role not in ('admin','manager','employee','viewer') then raise exception 'Invalid membership role.'; end if;
 select company_id,user_id into target_company,target_user from public.company_memberships where id=target_membership_id;
 if target_company is null then raise exception 'Membership not found.'; end if;
 if exists(select 1 from public.platform_owners where user_id=target_user) then raise exception 'Platform owner membership cannot be changed here.'; end if;
 update public.company_memberships set role=target_role where id=target_membership_id;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'membership_role_changed',target_company,jsonb_build_object('membership_id',target_membership_id,'role',target_role));
end; $$;

create or replace function public.platform_remove_member(target_membership_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare target_company uuid; target_user uuid;
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 select company_id,user_id into target_company,target_user from public.company_memberships where id=target_membership_id;
 if target_company is null then raise exception 'Membership not found.'; end if;
 if exists(select 1 from public.platform_owners where user_id=target_user) then raise exception 'Platform owner membership cannot be removed here.'; end if;
 delete from public.company_memberships where id=target_membership_id;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'membership_removed',target_company,jsonb_build_object('membership_id',target_membership_id,'user_id',target_user));
end; $$;

create or replace function public.platform_set_company_plan(target_company_id uuid,target_plan text,target_subscription_status text)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 if target_plan not in ('starter','professional','enterprise') then raise exception 'Invalid plan.'; end if;
 if target_subscription_status not in ('trial','active','past_due','cancelled') then raise exception 'Invalid subscription status.'; end if;
 update public.companies set plan=target_plan,subscription_status=target_subscription_status,updated_at=now() where id=target_company_id;
 if not found then raise exception 'Company not found.'; end if;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'subscription_updated',target_company_id,jsonb_build_object('plan',target_plan,'subscription_status',target_subscription_status));
end; $$;

revoke all on function public.platform_list_users() from public,anon;
revoke all on function public.platform_set_member_role(uuid,text) from public,anon;
revoke all on function public.platform_remove_member(uuid) from public,anon;
revoke all on function public.platform_set_company_plan(uuid,text,text) from public,anon;
grant execute on function public.platform_list_users() to authenticated;
grant execute on function public.platform_set_member_role(uuid,text) to authenticated;
grant execute on function public.platform_remove_member(uuid) to authenticated;
grant execute on function public.platform_set_company_plan(uuid,text,text) to authenticated;
