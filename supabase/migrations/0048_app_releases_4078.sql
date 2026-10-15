-- Qbolá · 0048 · Publicar la versión 4078 en la conversación «Qbolá».
--
-- Dato de producto (no de esquema): añade la entrega 4078 a `app_releases` para
-- que la app muestre las novedades y ofrezca la descarga del APK.
--
-- El APK se publica como asset de un GitHub Release
-- (`landing/release.ps1`); aquí solo se enlaza su URL de descarga.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4078,
  '1.0.5',
  'Contactos como ficha y galería en mosaico',
  E'- Contactos compartidos como ficha, con botón «Enviar mensaje».\n'
  '- Varias fotos o vídeos se agrupan en una galería en mosaico (estilo Telegram).\n'
  '- Vídeos y miniaturas con su proporción real, sin deformarse.\n'
  '- Checks con color: rosado al entregarse y rojo al leerse.\n'
  '- Puedes enviar un contacto o un QR desde el panel de adjuntos.\n'
  '- Correcciones de scroll y del panel de adjuntos.',
  'https://github.com/yerseyp/qbola/releases/download/v1.0.5/qbola-android-1.0.5.apk',
  144328722
)
on conflict (version_code) do update
  set version_name = excluded.version_name,
      title        = excluded.title,
      notes        = excluded.notes,
      apk_url      = excluded.apk_url,
      size_bytes   = excluded.size_bytes;
