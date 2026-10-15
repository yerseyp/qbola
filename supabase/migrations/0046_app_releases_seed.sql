-- Qbolá · 0046 · Entrada inicial de novedades.
--
-- Primera fila de `app_releases` para que la conversación «Qbolá» tenga contenido
-- desde el arranque. Es un **dato de producto**, no una migración de esquema: las
-- versiones siguientes se publican desde el panel SQL (ver 0045).
--
-- `version_code` debe ser el `versionCode` real del APK publicado (lo que lee el
-- teléfono vía `package_info_plus`). `apk_url` vacía = sin descarga directa.

insert into public.app_releases
  (version_code, version_name, title, notes, apk_url, size_bytes)
values (
  4071,
  '1.0.5',
  'Chat más compacto y barras flotantes',
  E'- Burbujas más compactas: la hora y los checks caben en la misma línea.\n'
  '- El navbar y el compositor ahora flotan sobre el fondo del chat.\n'
  '- Panel de emojis en el compositor.\n'
  '- Se conservan el fondo, la paleta y la lógica de mensajería.',
  '',
  null
)
on conflict (version_code) do nothing;
