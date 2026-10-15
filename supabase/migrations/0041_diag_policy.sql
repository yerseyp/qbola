-- 0041 · Diagnóstico TEMPORAL: definición real de las políticas de
-- `storage.objects` y del RLS efectivo. Se elimina en la limpieza final.

create or replace function public._qbola_diag_policies()
returns table (
  policyname text,
  roles text,
  cmd text,
  qual text,
  with_check text,
  rls_enabled boolean,
  table_owner text
)
language sql
security definer
set search_path = storage, public
as $$
  select
    p.policyname::text,
    array_to_string(p.roles, ',')::text,
    p.cmd::text,
    p.qual::text,
    p.with_check::text,
    c.relrowsecurity,
    pg_get_userbyid(c.relowner)::text
  from pg_policies p
  join pg_class c on c.relname = p.tablename and c.relnamespace = 'storage'::regnamespace
  where p.schemaname = 'storage' and p.tablename = 'objects'
  order by p.policyname;
$$;

revoke all on function public._qbola_diag_policies() from public, anon, authenticated;
grant execute on function public._qbola_diag_policies() to service_role;
