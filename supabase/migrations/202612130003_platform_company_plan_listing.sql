drop function if exists public.platform_list_companies();
create function public.platform_list_companies()
returns table(id uuid,name text,status text,created_at timestamptz,plan text,subscription_status text)
language plpgsql stable security definer set search_path=public,pg_temp
as $$
begin
 if not public.is_platform_owner() then raise exception 'Platform owner access required.' using errcode='42501'; end if;
 return query select c.id,c.name,c.status,c.created_at,c.plan,c.subscription_status from public.companies c order by c.created_at desc;
end; $$;
revoke all on function public.platform_list_companies() from public,anon;
grant execute on function public.platform_list_companies() to authenticated;
