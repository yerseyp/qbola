-- 0043 · Diagnóstico TEMPORAL: eventos de auditoría de Auth de las últimas
-- horas, para detectar errores de token/refresh alrededor del 404.
-- Se elimina en la limpieza final.

create or replace function public._qbola_diag_audit()
returns table (
  created_at timestamptz,
  action text,
  actor text,
  payload text
)
language sql
security definer
set search_path = auth, public
as $$
  select
    a.created_at,
    a.payload->>'action' as action,
    a.payload->>'actor_username' as actor,
    (a.payload->>'traits')::text as payload
  from auth.audit_log_entries a
  order by a.created_at desc
  limit 60;
$$;

revoke all on function public._qbola_diag_audit() from public, anon, authenticated;
grant execute on function public._qbola_diag_audit() to service_role;
