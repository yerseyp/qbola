# P2.4 — Audio (mensajes de voz)

Estado: **implementado y verificado** (E2E A↔B entre teléfono y emulador).
Alcance acordado: **grabar/parar → enviar → recibir → reproducir**. Sin waveform,
sin llamadas.

## 1. Decisiones de diseño (cerradas)

| Pregunta | Decisión | Motivo |
| --- | --- | --- |
| **Transporte** | **Inline en el `Envelope v1`** | Reutiliza `BlobStore` + `Envelope` + relay ya probados (P2.2/3.5); **no** se inventa otro canal. Límite: el clip debe caber en el sobre (≤ `kMaxEnvelopeBytes`). |
| **Códec / contenedor** | **AAC-LC en M4A** (`audio/mp4`) | Graba y reproduce igual en Android e iOS con `record` + `just_audio`, sin problemas de licencias. Opus queda reservado a una migración futura (`audio/ogg`). |
| **Alcance v1** | Grabar/parar, enviar, recibir, reproducir | La duración se deriva del propio archivo al reproducir: **sin columnas nuevas** en SQLite ni migración de esquema. |

## 2. Contrato del mensaje de voz (v1)

- `contentType` del `MessagePayload` = `MessageContentType.audio` (wire `2`,
  Anexo G.1).
- `body` = **bytes crudos del contenedor M4A**, sin cabecera propia. No hay
  descriptor separado: el tipo ya viaja en el payload y el resto de metadatos
  (duración) se obtiene al decodificar en el reproductor.
- `BlobRef.contentType` en el almacén local = `audio/mp4`.

### Límites

- Bitrate objetivo: **24 kbps** (mono, 44.1 kHz) → ~3 000 B/s.
- Duración máxima: **20 s** → ~60 000 B de audio.
- Tope duro: `body` ≤ `kMaxPayloadBodyBytesV2` (65 345 B). Si al detener la
  grabación el archivo lo supera, el envío se **rechaza** con aviso (no se sella
  nada).
- El sobre sellado completo sigue por debajo de `kMaxEnvelopeBytes` (65 740 B).

### Qué NO incluye v1

- Clips más largos que el tope del sobre: requieren un almacén externo
  (Supabase Storage) + referencia, **fuera de alcance**.
- Fragmentación sobre el relay.
- Waveform y metadatos persistidos (duración/códec) en la base local.

## 3. Flujo extremo a extremo

Reutiliza exactamente el camino del texto (P2.2), cambiando solo el tipo:

1. **Grabar** (`record`): `AudioRecorder.start(RecordConfig(aacLc, 24 kbps,
   44.1 kHz, mono), path: <temp>.m4a)`. Botón push-to-talk en el composer;
   parar = enviar, o cancelar = descartar.
2. **Almacenar** en el `BlobStore` local cifrado: `blobs.put(bytes,
   contentType: 'audio/mp4')`.
3. **Persistir** el mensaje: `MessagingService.createOutgoing(contentType:
   audio, payloadRef: ref)` → fila `messages` + `outbox` (prioridad 5, entre
   texto y media).
4. **Sellar** (`sealOutgoing`): lee el blob y lo cifra dentro del `Envelope v1`
   (E2EE hacia el destinatario). **El audio viaja inline**, cifrado.
5. **Relay**: `RelayMessaging.send` deposita el sobre y publica el poke de
   Realtime (3.5).
6. **Recepción**: `handleIncoming` → abre el sobre → `blobs.put(body,
   'audio/mp4')` → persiste el mensaje; el cuerpo queda cifrado en reposo.
7. **Reproducir**: la burbuja lee el blob, lo escribe en un fichero temporal y
   lo reproduce con `just_audio`; el temporal se borra al terminar/descartar.

## 4. UI

- **Composer**: con el campo vacío aparece un botón **micrófono**; al pulsarlo
  el composer se sustituye por una barra de grabación (punto rojo, tiempo,
  **cancelar** y **enviar**). Auto-parada al llegar a 20 s.
- **Burbuja de audio**: botón play/pausa + barra de progreso + tiempo. La
  duración se conoce tras la primera reproducción (setFilePath).
- Sin cambios en la lista de chats: la vista previa sigue mostrando el
  placeholder `🎙️ Audio`.

## 5. Dependencias y permisos

- Paquetes: `record` (grabación) y `just_audio` (reproducción).
- Android: permiso `RECORD_AUDIO` en `AndroidManifest.xml`. `record_android`
  exige **minSdk 24**, que es el mínimo por defecto de Flutter (sin cambios en
  Gradle).
- iOS: `NSMicrophoneUsageDescription` en `Info.plist`.

## 6. Verificación

- `flutter analyze` 🟢 · `flutter test` 🟢 **282**.
- **Emulador (verificado):** grabar (botón micrófono → barra "Grabando…"),
  enviar (burbuja "Mensaje de voz"; el contador del relay sube) y **reproducir**
  (progreso `0:11 · 0:13`). El logcat confirma el codificador
  `audio/mp4a-latm` a **24 kbps, mono, 44.1 kHz** (`MediaCodecEncoder`).
- **E2E A↔B (verificado en dispositivo):** teléfono ↔ emulador; los mensajes de
  voz **llegan y se reproducen** en ambos lados.
