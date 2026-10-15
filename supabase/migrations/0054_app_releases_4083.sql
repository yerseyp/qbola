-- Qbolá · 0054 · Publicar la versión 4083 en la conversación «Qbolá».
--
-- Dato de producto: añade la entrega 4083 (descolgar se refleja de inmediato y
-- menos latencia al aceptar desde el aviso).
--
-- El APK se publica como asset del GitHub Release v1.0.5
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4083,
  '1.0.5',
  'Llamadas: descolgar al instante',
  E'- Al descolgar, la pantalla pasa a «Conectando…» de inmediato (antes esperaba a la red).\n'
  '- La credencial TURN y el micrófono se preparan en paralelo.\n'
  '- La acción de la notificación se aplica sin esperar a la señalización.\n'
  '- Arranque de la sesión más rápido.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144618612
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
