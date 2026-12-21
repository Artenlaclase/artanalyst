-- F2.3-B: lectura de vigencia verificada por el servidor, nunca por reloj cliente.
begin;
create function public.student_access_until()
returns timestamptz
language sql stable security invoker set search_path = ''
as $$
  select max(e.expires_at)
  from public.access_entitlements e
  join public.profiles p on p.id = e.user_id
  where e.user_id = (select auth.uid())
    and p.role = 'student' and p.is_anonymous_student
    and e.modality = 'student_code' and e.status = 'active'
    and e.starts_at <= now() and e.expires_at > now();
$$;
revoke all on function public.student_access_until() from public, anon, authenticated, service_role;
grant execute on function public.student_access_until() to authenticated;
commit;
