-- Qbolá · 0052 · Publicar la versión 4081 en la conversación «Qbolá».
--
-- Dato de producto: añade la entrega 4081 a `app_releases` para que la app
-- ofrezca la actualización con los arreglos de la notificación de llamada.
--
-- El APK se publica como asset del GitHub Release v1.0.5
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4081,
  '1.0.5',
  'Llamadas: aceptar desde el aviso y control único',
  E'- Aceptar y Rechazar en la notificación funcionan siempre (app abierta, en segundo plano o recién abierta).\n'
  '- La notificación muestra el nombre de quien llama, con Aceptar en verde y Rechazar en rojo.\n'
  '- Un solo control deslizante en la pantalla de llamada: hacia la izquierda cuelga, hacia la derecha descuelga.\n'
  '- Abrir una conversación carga más rápido.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144618612
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
