-- Qbolá · 0051 · Publicar la versión 4080 en la conversación «Qbolá».
--
-- Dato de producto: añade la entrega 4080 a `app_releases` para que la app
-- muestre las novedades y ofrezca la actualización desde el chat «Qbolá».
--
-- El APK se publica como asset del GitHub Release v1.0.5
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4080,
  '1.0.5',
  'Llamadas: aceptar y rechazar desde el aviso',
  E'- Aceptar y Rechazar en la notificación de llamada funcionan de verdad, sin volver a aceptar en la pantalla.\n'
  '- Colgar desde el aviso de la llamada en curso.\n'
  '- El icono de Qbolá ya aparece correcto en las notificaciones.\n'
  '- Pantalla de llamada nueva, con identidad cubana contemporánea.\n'
  '- Controles por deslizamiento para responder, rechazar y colgar (compatibles con TalkBack).\n'
  '- Estados reales de la llamada: llamando, conectando, en curso, en espera, ocupado, rechazada, finalizada y error de conexión.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144602228
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
