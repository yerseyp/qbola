-- 0040 · Diagnóstico TEMPORAL: sesiones de Auth más recientes y si su usuario
-- tiene fila enrolada en `devices`. Sirve para detectar una sesión anónima
-- nueva (no enrolada) que explique el 404 al firmar la URL del adjunto.
-- Se elimina en la migración 0041.

create or replace function public._qbola_diag_sessions()
returns table (
  user_id uuid,
  session_created timestamptz,
  session_updated timestamptz,
  not_after timestamptz,
  user_agent text,
  is_anonymous boolean,
  enrolled boolean,
  devices_count integer
)
language sql
security definer
set search_path = auth, public
as $$
  select
    s.user_id,
    s.created_at,
    s.updated_at,
    s.not_after,
    s.user_agent,
    (u.is_anonymous is true),
    exists (select 1 from public.devices d where d.auth_user_id = s.user_id),
    (select count(*)::int from public.devices d where d.auth_user_id = s.user_id)
  from auth.sessions s
  join auth.users u on u.id = s.user_id
  order by s.updated_at desc
  limit 40;
$$;

revoke all on function public._qbola_diag_sessions() from public, anon, authenticated;
grant execute on function public._qbola_diag_sessions() to service_role;
