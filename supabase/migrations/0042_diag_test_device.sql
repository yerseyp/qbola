-- 0042 · Diagnóstico TEMPORAL: dispositivo ficticio para reproducir la firma
-- de URL con un JWT real (usuario anónimo de prueba). Se borra en la limpieza.

insert into public.devices (device_id, recipient_hint, signing_pubkey, auth_user_id)
values (
  'QBOLATEST0000000000000001',
  '\x1f94c34213c46d0fcb90315c30e995e2'::bytea,
  '\x1111111111111111111111111111111111111111111111111111111111111111'::bytea,
  '4f820257-9e0c-473c-9156-adf1eb72f94b'::uuid
)
on conflict (device_id) do update
  set recipient_hint = excluded.recipient_hint,
      auth_user_id = excluded.auth_user_id;
