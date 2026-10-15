-- 0044 · Limpieza de los diagnósticos temporales (0039–0043).

drop function if exists public._qbola_diag_objects(text);
drop function if exists public._qbola_diag_sessions();
drop function if exists public._qbola_diag_policies();
drop function if exists public._qbola_diag_audit();

delete from public.devices where device_id = 'QBOLATEST0000000000000001';
