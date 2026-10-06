-- P2.2 Paso 3.3 · La Edge Function escribe en relay_challenges usando service_role.
-- service_role ignora RLS, pero necesita privilegios de tabla (GRANT).
grant select, insert, update, delete on public.relay_challenges to service_role;
