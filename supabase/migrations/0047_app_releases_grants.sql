-- Qbolá · 0047 · Permisos de lectura de `app_releases`.
--
-- El GRANT decide **si el rol puede tocar la tabla**; RLS decide **qué filas**
-- ve. La política de 0045 habilita la lectura pública, pero faltaba el permiso
-- de tabla: la anon key recibía «permission denied for table app_releases»
-- (42501). Solo lectura: no se conceden INSERT/UPDATE/DELETE.

grant select on public.app_releases to anon, authenticated;
