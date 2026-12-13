-- Secure company invitations. Invitations are email-bound, one-time and expire after seven days.
create table if not exists public.company_invitations(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 email text not null,
 role text not null check(role in ('manager','employee','viewer')),
 token_hash text not null unique,
 invited_by uuid references auth.users(id) on delete set null,
 expires_at timestamptz not null default now()+interval '7 days',
 accepted_at timestamptz,
 accepted_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 check(length(trim(email)) between 5 and 320)
);
create index if not exists company_invitations_company_idx on public.company_invitations(company_id,created_at desc);
alter table public.company_invitations enable row level security;
create policy "Company admins read invitations" on public.company_invitations
 for select to authenticated using(public.is_company_admin(company_id));
revoke all on public.company_invitations from anon,authenticated;
grant select on public.company_invitations to authenticated;

create or replace function public.create_company_invitation(target_company_id uuid,target_email text,target_role text)
returns text
language plpgsql
security definer
set search_path=public,auth,pg_temp
as $$
declare token text; normalized_email text;
begin
 if not public.is_company_admin(target_company_id) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 normalized_email:=lower(trim(target_email));
 if normalized_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter a valid invitation email address.' using errcode='22023'; end if;
 if target_role not in ('manager','employee','viewer') then raise exception 'Choose manager, employee or viewer access.' using errcode='22023'; end if;
 if target_role='employee' and not exists(select 1 from public.hr_employees e where e.company_id=target_company_id and e.email is not null and lower(trim(e.email))=normalized_email) then
  raise exception 'Add the employee record with this same email address before creating an employee invitation.' using errcode='23514';
 end if;
 if exists(select 1 from public.company_memberships m join auth.users u on u.id=m.user_id where m.company_id=target_company_id and lower(u.email)=normalized_email) then
  raise exception 'This email address already has access to the company.' using errcode='23505';
 end if;
 token:=encode(gen_random_bytes(32),'hex');
 insert into public.company_invitations(company_id,email,role,token_hash,invited_by)
 values(target_company_id,normalized_email,target_role,encode(digest(token,'sha256'),'hex'),auth.uid());
 return token;
end;
$$;

create or replace function public.company_list_members(target_company_id uuid)
returns table(membership_id uuid,user_id uuid,email text,role text,joined_at timestamptz)
language plpgsql
stable
security definer
set search_path=public,auth,pg_temp
as $$
begin
 if not public.is_company_admin(target_company_id) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 return query select m.id,m.user_id,u.email::text,m.role,m.created_at
 from public.company_memberships m join auth.users u on u.id=m.user_id
 where m.company_id=target_company_id order by m.created_at;
end;
$$;

create or replace function public.company_list_invitations(target_company_id uuid)
returns table(id uuid,email text,role text,expires_at timestamptz,accepted_at timestamptz,created_at timestamptz)
language plpgsql
stable
security definer
set search_path=public,pg_temp
as $$
begin
 if not public.is_company_admin(target_company_id) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 return query select i.id,i.email,i.role,i.expires_at,i.accepted_at,i.created_at
 from public.company_invitations i where i.company_id=target_company_id order by i.created_at desc;
end;
$$;

create or replace function public.company_set_member_role(target_membership_id uuid,target_role text)
returns void
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare target_company uuid; target_user uuid; current_role text;
begin
 if target_role not in ('manager','employee','viewer') then raise exception 'Company admins cannot grant administrator access.' using errcode='22023'; end if;
 select company_id,user_id,role into target_company,target_user,current_role from public.company_memberships where id=target_membership_id;
 if target_company is null or not public.is_company_admin(target_company) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 if target_user=auth.uid() then raise exception 'You cannot change your own company role here.' using errcode='42501'; end if;
 if current_role='admin' then raise exception 'Company administrator roles can only be changed by the platform owner.' using errcode='42501'; end if;
 if target_role='employee' and not exists(select 1 from public.hr_employees e join auth.users u on u.id=target_user where e.company_id=target_company and e.email is not null and lower(trim(e.email))=lower(trim(u.email))) then
  raise exception 'Add an employee record with the same email address before assigning Employee access.' using errcode='23514';
 end if;
 if exists(select 1 from public.platform_owners where user_id=target_user) then raise exception 'Platform owner membership cannot be changed here.' using errcode='42501'; end if;
 update public.company_memberships set role=target_role where id=target_membership_id;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'company_member_role_changed',target_company,jsonb_build_object('membership_id',target_membership_id,'role',target_role));
end;
$$;

create or replace function public.accept_company_invitation(target_token text)
returns table(company_id uuid,company_name text,role text)
language plpgsql
security definer
set search_path=public,auth,pg_temp
as $$
declare invitation public.company_invitations; account_email text;
begin
 if auth.uid() is null then raise exception 'Sign in before accepting a company invitation.' using errcode='42501'; end if;
 select lower(email) into account_email from auth.users where id=auth.uid();
 select * into invitation from public.company_invitations
 where token_hash=encode(digest(target_token,'sha256'),'hex')
 for update;
 if not found then raise exception 'Invitation link is invalid.' using errcode='P0002'; end if;
 if account_email is null or lower(invitation.email)<>lower(account_email) then raise exception 'Sign in with the email address this invitation was sent to.' using errcode='42501'; end if;
 if invitation.accepted_at is not null then
  if invitation.accepted_by=auth.uid() then
   return query select c.id,c.name,invitation.role from public.companies c where c.id=invitation.company_id;
   return;
  end if;
  raise exception 'This invitation has already been used.' using errcode='55000';
 end if;
 if invitation.role='employee' and not exists(select 1 from public.hr_employees e where e.company_id=invitation.company_id and e.email is not null and lower(trim(e.email))=lower(account_email)) then
  raise exception 'Ask your company administrator to add your employee record using this same email address before accepting the invitation.' using errcode='23514';
 end if;
 if invitation.expires_at<=now() then raise exception 'This invitation has expired. Ask your administrator for a new link.' using errcode='55000'; end if;
 insert into public.company_memberships(company_id,user_id,role)
 values(invitation.company_id,auth.uid(),invitation.role)
 on conflict(company_id,user_id) do nothing;
 update public.company_invitations set accepted_at=now(),accepted_by=auth.uid() where id=invitation.id;
 return query select c.id,c.name,invitation.role from public.companies c where c.id=invitation.company_id;
end;
$$;

-- New users can join an invited company at sign-up. The token is stored hashed and matched to the verified address.
create or replace function public.create_initial_company_for_user()
returns trigger
language plpgsql
security definer
set search_path=public,auth,pg_temp
as $$
declare company_label text; created_company_id uuid; invite_token text; invitation public.company_invitations;
begin
 invite_token:=nullif(trim(coalesce(new.raw_user_meta_data->>'company_invitation_token','')),'');
 if invite_token is not null then
  -- Do not consume a bearer link until Supabase has confirmed the invited email.
  -- If confirmation is disabled, the signed-in app accepts it through the RPC.
  if new.email_confirmed_at is null then return new; end if;
  select * into invitation from public.company_invitations
  where token_hash=encode(digest(invite_token,'sha256'),'hex')
    and lower(email)=lower(new.email)
    and accepted_at is null and expires_at>now()
  for update;
  if not found then raise exception 'Company invitation is invalid, expired or does not match this email address.' using errcode='42501'; end if;
  if invitation.role='employee' and not exists(select 1 from public.hr_employees e where e.company_id=invitation.company_id and e.email is not null and lower(trim(e.email))=lower(new.email)) then
   raise exception 'Create the employee record with this email address before accepting an employee invitation.' using errcode='23514';
  end if;
  insert into public.company_memberships(company_id,user_id,role)
  values(invitation.company_id,new.id,invitation.role)
  on conflict(company_id,user_id) do nothing;
  update public.company_invitations set accepted_at=now(),accepted_by=new.id where id=invitation.id;
  return new;
 end if;
 company_label:=nullif(trim(coalesce(new.raw_user_meta_data->>'company_name','')),'');
 if company_label is null then return new; end if;
 insert into public.companies(name) values(company_label) returning id into created_company_id;
 insert into public.company_memberships(company_id,user_id,role) values(created_company_id,new.id,'admin');
 return new;
end;
$$;

revoke all on function public.create_company_invitation(uuid,text,text) from public,anon;
revoke all on function public.company_list_members(uuid) from public,anon;
revoke all on function public.company_list_invitations(uuid) from public,anon;
revoke all on function public.company_set_member_role(uuid,text) from public,anon;
revoke all on function public.accept_company_invitation(text) from public,anon;
grant execute on function public.create_company_invitation(uuid,text,text) to authenticated;
grant execute on function public.company_list_members(uuid) to authenticated;
grant execute on function public.company_list_invitations(uuid) to authenticated;
grant execute on function public.company_set_member_role(uuid,text) to authenticated;
grant execute on function public.accept_company_invitation(text) to authenticated;

create or replace function public.company_remove_member(target_membership_id uuid)
returns void
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare target_company uuid; target_user uuid; target_role text;
begin
 select company_id,user_id,role into target_company,target_user,target_role
 from public.company_memberships where id=target_membership_id;
 if target_company is null or not public.is_company_admin(target_company) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 if target_user=auth.uid() then raise exception 'You cannot remove your own company access.' using errcode='42501'; end if;
 if target_role='admin' or exists(select 1 from public.platform_owners where user_id=target_user) then raise exception 'Administrator and platform-owner access must be changed by the platform owner.' using errcode='42501'; end if;
 delete from public.company_memberships where id=target_membership_id;
 insert into public.platform_audit_events(actor_user_id,action,target_company_id,details)
 values(auth.uid(),'company_member_removed',target_company,jsonb_build_object('membership_id',target_membership_id,'user_id',target_user));
end;
$$;

create or replace function public.company_revoke_invitation(target_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare target_company uuid; target_accepted timestamptz;
begin
 select company_id,accepted_at into target_company,target_accepted from public.company_invitations where id=target_invitation_id;
 if target_company is null or not public.is_company_admin(target_company) then raise exception 'Company administrator permission required.' using errcode='42501'; end if;
 if target_accepted is not null then raise exception 'An accepted invitation cannot be revoked.' using errcode='55000'; end if;
 delete from public.company_invitations where id=target_invitation_id;
end;
$$;

revoke all on function public.company_remove_member(uuid) from public,anon;
revoke all on function public.company_revoke_invitation(uuid) from public,anon;
grant execute on function public.company_remove_member(uuid) to authenticated;
grant execute on function public.company_revoke_invitation(uuid) to authenticated;
