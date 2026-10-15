-- 0038 · Limpieza de los diagnósticos temporales (0036/0037).

drop function if exists public._qbola_diag_probe();

delete from public.devices where device_id = 'QBOLADIAG00000000000000001';
