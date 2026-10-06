-- P2.2 Paso 3.3 · Limpieza de residuos de los tests de T4 en el relay
-- (deviceId del vector usado por el smoke test). Los usuarios anónimos creados
-- por el smoke test no se tocan aquí (se depuran desde Auth cuando convenga).
delete from public.relay_challenges where device_id = 'M6GT38D1M6GT38D1M6GT38D1M4';
delete from public.devices where device_id = 'M6GT38D1M6GT38D1M6GT38D1M4';
