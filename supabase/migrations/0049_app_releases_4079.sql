-- Qbolá · 0049 · Publicar la versión 4079 (instrumentación de medición).
--
-- Dato de producto: añade la entrega 4079 a `app_releases` para que la app
-- ofrezca la actualización desde la conversación «Qbolá».
--
-- El APK se publica como asset del GitHub Release v1.0.5
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4079,
  '1.0.5',
  'Medición de datos y velocidad',
  E'- Panel de medición de datos y velocidad (toca el indicador de red).\n'
  '- Consumo separado por tipo: mensajes, adjuntos y llamadas.\n'
  '- Base para optimizar el uso de datos móviles.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144476378
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
