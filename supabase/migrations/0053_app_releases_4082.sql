-- Qbolá · 0053 · Publicar la versión 4082 en la conversación «Qbolá».
--
-- Dato de producto: añade la entrega 4082 (arreglo del control de llamada tras
-- aceptar y medición de la apertura de chat).
--
-- El APK se publica como asset del GitHub Release v1.0.5
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4082,
  '1.0.5',
  'Llamadas: control único y aceptar sin repetir',
  E'- Tras aceptar desde el aviso ya no se vuelve a pedir aceptar: se ve «Conectando…».\n'
  '- Un solo control deslizante: a la izquierda rechaza o cuelga, a la derecha acepta.\n'
  '- Apertura de conversaciones medida y más rápida.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144618612
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
