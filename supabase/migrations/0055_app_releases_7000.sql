-- Qbolá · 0055 · Publicar la versión 1.0.5+7000 en la conversación «Qbolá».
--
-- Dato de producto (no de esquema): añade la entrega 7000 a `app_releases` para
-- que la app muestre las novedades y ofrezca la descarga del APK. El APK es el
-- asset `qbola-android-1.0.5.apk` del GitHub Release `v1.0.5`.

-- Privilegios para publicar vía PostgREST con el service_role (la tabla quedó sin
-- GRANT, lo que devolvía 403 al publicar desde el panel/API).
grant select, insert, update on public.app_releases to service_role;

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  7000,
  '1.0.5',
  'Nearby: origen del transporte y reenvío seguro',
  E'- Recepción consciente del origen del transporte (LAN o relay) con identidad autenticada.\n'
  '- Deduplicación de reenvío y elegibilidad del gateway (preparación, sin activar).\n'
  '- ACK de LAN solo si hay consumidor; menos pérdidas silenciosas.\n'
  '- Clasificación de fallos de envío y respaldo por relay más precisos.\n'
  '- Diagnóstico de Nearby y del descubrimiento en la red local.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144848240
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
