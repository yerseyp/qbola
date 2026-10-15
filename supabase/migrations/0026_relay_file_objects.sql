-- 0026 · Relay de objetos ciego (adjuntos grandes: documentos, fotos, vídeo).
--
-- Problema: el `Envelope v1` tiene un tope duro de ~64 KB, así que el contenido
-- de un archivo grande (p. ej. un APK) no puede viajar dentro del sobre. El
-- audio (P2.4) sí cabe inline; los archivos, no.
--
-- Solución: el archivo se **cifra en el cliente** (XChaCha20-Poly1305 con una
-- clave aleatoria por archivo) y se deposita en un bucket privado. Por el relay
-- de sobres viaja solo un **descriptor diminuto** (clave + nonce + id + tamaño +
-- nombre + mime) dentro del `Envelope v1` ya cifrado E2E. El servidor **nunca**
-- ve la clave ni el contenido: solo ciphertext opaco.
--
-- Esto NO es "almacenamiento central de archivos" (prohibido en la
-- especificación §63): es una extensión del relay ciego, de un solo salto y
-- atado al buzón del destinatario, igual que `envelopes`.
--
-- Ruta del objeto: `<hint_destinatario:16B hex>/<objeto:16B hex>`.
--   - El primer segmento ata el objeto al buzón del **destinatario** (su hint,
--     el mismo de `devices.recipient_hint` y de `envelopes.recipient_hint`).
--   - El segundo es un identificador aleatorio por archivo (nunca el nombre
--     real, que va cifrado en el descriptor).

-- S1 · Bucket privado. Sin acceso anónimo; solo la API de Storage con JWT.
insert into storage.buckets (id, name, public, file_size_limit)
values ('qbola-files', 'qbola-files', false, 52428800)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit;

-- S2 · Alta: cualquier dispositivo autenticado puede depositar un objeto en el
--      buzón de OTRO (para enviarle un adjunto). La ruta debe respetar el
--      formato `<hint_dest>/<objeto>`, ambos de 16 B en hex; nada de rutas
--      arbitrarias. Se usa `string_to_array` (no `storage.foldername`, que
--      descarta el último segmento, el propio nombre del objeto).
drop policy if exists qbola_files_insert on storage.objects;
create policy qbola_files_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'qbola-files'
    and array_length(string_to_array(name, '/'), 1) = 2
    and (string_to_array(name, '/'))[1] ~ '^[0-9a-f]{32}$'
    and (string_to_array(name, '/'))[2] ~ '^[0-9a-f]{32}$'
  );

-- S3 · Lectura: solo el destinatario (su hint = primer segmento) o el propio
--      emisor que lo subió (para poder re-descargar lo que envió).
drop policy if exists qbola_files_select on storage.objects;
create policy qbola_files_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'qbola-files'
    and (
      owner = auth.uid()
      or (string_to_array(name, '/'))[1] = (
        select encode(d.recipient_hint, 'hex')
        from public.devices d
        where d.auth_user_id = auth.uid()
      )
    )
  );

-- S4 · Borrado: solo el emisor que lo subió (limpieza best-effort tras la
--      entrega). Sin política UPDATE: los objetos son inmutables.
drop policy if exists qbola_files_delete on storage.objects;
create policy qbola_files_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'qbola-files' and owner = auth.uid());

-- Pendiente (siguiente iteración): purga periódica de objetos huérfanos por
-- antigüedad (pg_cron). Hoy la limpieza es del emisor tras la entrega.
