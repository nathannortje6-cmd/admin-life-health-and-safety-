-- Database-enforced per-user evidence upload rate limit (30 files per rolling hour).
create table if not exists public.evidence_upload_events(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null references public.companies(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now()
);
create index if not exists evidence_upload_events_user_window_idx
 on public.evidence_upload_events(company_id,user_id,created_at desc);
alter table public.evidence_upload_events enable row level security;
revoke all on public.evidence_upload_events from public,anon,authenticated;

create or replace function public.reserve_evidence_upload(target_company_id uuid)
returns integer
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare recent_count integer;
begin
 if auth.uid() is null or not public.is_company_admin(target_company_id) then
  raise exception 'Company administrator permission required.' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(target_company_id::text||auth.uid()::text,0));
 select count(*) into recent_count from public.evidence_upload_events
 where company_id=target_company_id and user_id=auth.uid() and created_at>=now()-interval '1 hour';
 if recent_count>=30 then
  raise exception 'Upload limit reached. Try again after some recent uploads have aged out.' using errcode='54000';
 end if;
 insert into public.evidence_upload_events(company_id,user_id) values(target_company_id,auth.uid());
 return recent_count+1;
end;
$$;
revoke all on function public.reserve_evidence_upload(uuid) from public,anon;
grant execute on function public.reserve_evidence_upload(uuid) to authenticated;
