-- Qbolá · 0045 · Novedades y actualizaciones de la app.
--
-- Tabla **pública de solo lectura**: la app consulta la última versión publicada
-- para mostrar el historial de cambios y ofrecer la actualización desde la
-- conversación «Qbolá». No contiene datos de usuarios ni material cifrado, así
-- que no compromete la privacidad del relay.
--
-- Escritura: **solo** el `service_role` (SQL/panel). Al no definir políticas de
-- INSERT/UPDATE/DELETE, ni `anon` ni `authenticated` pueden publicar versiones.

create table if not exists public.app_releases (
  version_code integer primary key,           -- build (parte +build de pubspec.yaml)
  version_name text        not null,          -- versión semántica (X.Y.Z)
  title        text        not null,          -- titular de la entrega
  notes        text        not null default '', -- notas (una viñeta por línea, prefijo "- ")
  apk_url      text        not null default '', -- URL directa del APK ("''" = sin descarga)
  size_bytes   bigint,                        -- tamaño aproximado del APK
  published_at timestamptz not null default now()
);

comment on table public.app_releases is
  'Novedades y versiones publicadas de Qbolá (lectura pública).';

alter table public.app_releases enable row level security;

-- Lectura pública: es información de producto, no privada.
drop policy if exists app_releases_read on public.app_releases;
create policy app_releases_read
  on public.app_releases
  for select
  to anon, authenticated
  using (true);

-- Sin políticas de escritura: publicar una versión es cosa del service_role.
--
-- Para publicar una versión nueva (ajusta versión, notas y URL del APK), desde
-- el panel SQL con el service_role:
--
--   insert into public.app_releases
--     (version_code, version_name, title, notes, apk_url, size_bytes)
--   values (
--     4071, '1.0.5', 'Chat compacto y barras flotantes',
--     E'- Burbujas más compactas (hora y checks en la misma línea)\n'
--     '- Navbar y compositor flotantes, con el fondo visible alrededor',
--     'https://github.com/<usuario>/<repo>/releases/download/v1.0.5/qbola-android-1.0.5.apk',
--     139000000
--   )
--   on conflict (version_code) do update
--     set version_name = excluded.version_name,
--         title        = excluded.title,
--         notes        = excluded.notes,
--         apk_url      = excluded.apk_url,
--         size_bytes   = excluded.size_bytes;
--
-- Nota: el APK lo publica `landing/release.ps1` como asset de un GitHub Release;
-- usa esa misma URL de descarga aquí.
