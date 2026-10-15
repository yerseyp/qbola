# Qbolá File Experience — roadmap (FV / ST)

> **Qué es.** La línea de trabajo que convierte los adjuntos de Qbolá (hoy una
> tarjeta + «Abrir») en una **experiencia de medios propia**: previsualización en
> el chat y **visores internos** por formato, sin salir de la app.
>
> **Regla que no se toca.** Esto **no** modifica el protocolo E2E ni el cifrado.
> El descriptor del archivo sigue siendo el mismo (`id`, `name`, `mimeType`,
> `size`, `key`, `nonce`); la app **descarga bajo demanda → descifra local → pasa
> los bytes**. El visor nunca conoce claves ni habla con Supabase.

---

## 1. Arquitectura

```text
Archivo (descriptor E2E)
        │
   MIME + extensión
        │
   FileVisual  (familia, color, glifo, carril)      ← file_type_visual.dart
        │
   ┌────┴─────────────┬───────────────────┐
 Chat              Preview             Viewer
   │                  │                   │
 sello            miniatura        pantalla completa
(FileMessageBubble)              (FileViewerRouter → FileViewer)
```

- **`FileVisual`** resuelve el aspecto por MIME/extensión. No hay tipos nuevos en
  `MessageContentType`: PDF, APK, MP3, ZIP… son **documento** a nivel de
  protocolo y se distinguen por MIME + extensión.
- **`FileViewerRouter`** (`lib/ui/viewer/file_viewer.dart`) recorre los visores
  registrados y usa el primero que declare `supports(visual)`. Si ninguno aplica,
  cae en `SystemFileViewer` (temporal + abrir con el sistema).
- **Registrar un visor nuevo** = añadirlo a `buildQbolaFileViewers()`
  (`lib/ui/viewer/system_file_viewer.dart`). Nada más cambia.

---

## 2. Estado hoy

| Pieza | Estado |
| --- | --- |
| Ajustes de chat A–D (HUD de diagnóstico tras Ajustes → Avanzado; tarjeta completa al toque; icono descargar/progreso/abrir/reintentar; sello 44×44) | ✅ **Hecho** |
| FV1 · Fundación (`FileViewerArgs`, `FileViewer`, `FileViewerRouter`, `FileViewerScope`, `SystemFileViewer`) | ✅ **Hecho** |
| FV2 · Imagen + Vídeo + Audio | ✅ **Hecho** |
| FV3 · PDF | ✅ **Hecho** (falta búsqueda de texto) |
| FV4 · TXT / JSON / código | ✅ **Hecho** (falta resaltado de sintaxis) |
| FV5 · Office (DOCX/XLSX/PPTX/CSV) | ✅ **Hecho** |
| FV6–FV8 | ⏳ Pendiente |
| Lista de conversaciones (preview por tipo + badge de no leídos) | ✅ **Hecho** |
| FV9 · Siluetas v1.1 | ⏳ Pendiente (después de FV8) |
| ST1–ST6 · Stickers | ⏳ Pendiente |

Nota: el **% numérico** ya está disponible en **descarga y subida** —`storage.download()`/`uploadBinary` de Supabase no exponen progreso, así que ambas transferencias se hacen **por streaming** con el cliente HTTP del sistema, contando bytes (la descarga sobre una URL firmada y la subida replicando el `multipart/form-data` del SDK). Esto **no** cambia el contrato de `FileViewer` ni el de `FileTransfer` (el callback `onProgress` es opcional).

---

## 3. Roadmap de fases

| Fase | Contenido | Detalle |
| --- | --- | --- |
| **FV1** | Base del visor | `FileViewerRouter`, `FileViewer`, `FileViewerArgs`, `FileViewerScope` + navegación desde la burbuja. ✅ |
| **FV2** | 🖼️ Imagen · 🎬 Vídeo · 🎵 Audio | Imagen: pantalla completa, pinch-zoom, doble toque, arrastre con zoom, cerrar con gesto, fondo oscuro, guardar/compartir. Vídeo: reproducción interna (play/pause, seek, barra, volumen, pantalla completa, controles que se ocultan). Audio: reproductor interno, **separado de las notas de voz**. ✅ |
| **FV3** | 📕 PDF | Lector propio: scroll vertical, zoom, página actual, saltar a página, búsqueda, modo oscuro opcional, abrir desde el chat, descarga bajo demanda. ✅ |
| **FV4** | 📝 TXT / JSON / código | Fuente monoespaciada, números de línea, copiar/compartir, detección de lenguaje; detección binaria y límites de memoria. **Búsqueda: FV4.4.** ✅ |
| **FV5** | 📊 DOCX / XLSX / PPTX | Parsers **propios de solo lectura** sobre `archive` + `xml` (offline, sin WebView ni SDK nativo) con `DocxViewer`/`SheetViewer`/`PptxViewer`; parseo en isolate y límites de memoria. ✅ |
| **FV6** | 📦 ZIP / RAR / 7Z | No «abrir»: mostrar **contenido** (árbol de ficheros) **sin descomprimir** (mejor también en seguridad). **ZIP ✅** (nativo, por tabla de contenidos); **RAR/7Z ⏳** (avisan y ofrecen abrir con el sistema: `archive` no trae decodificador puro en Dart). |
| **FV7** | 📱 APK | Ficha del APK (nombre, tamaño, tipo). **La instalación la sigue haciendo Android** (flujo y permisos del sistema, nunca silenciosa). ✅ |
| **FV8** | 🖼️ SVG | Tratarlo como imagen/vector: **visor con zoom, fondo claro/oscuro** y tamaño (`flutter_svg`). Miniatura renderizada en el chat: pendiente. ✅ |
| **FV9** | ✨ Siluetas v1.1 | Solo **después** de FV8. |

### 3.1 Stickers (línea ST, futura)

Tres niveles, reutilizando la misma base de medios (cifrado, almacenamiento
local, descifrado, MIME, previews):

1. **Emojis Unicode del sistema** — no se reinventan: los aporta el teclado.
   Un emoji solo (p. ej. `😂`) se presenta más grande que uno dentro de texto.
2. **Stickers de Qbolá** — `PNG / WEBP / GIF / WEBM / SVG`, según lo que se
   decida soportar.
3. **Importar packs** — desde la galería y desde Telegram (exportar/compartir →
   importar pack). Ojo: los stickers de Telegram **no** son solo imágenes
   (estáticos, animados, vídeo); de ahí la necesidad de un *Media/Asset Resolver*
   que distinga `static image` / `animated image` / `video sticker` /
   `vector asset`.

Modelo conceptual previsto:

```text
StickerPack { id, name, author, cover, stickers[], createdAt }
Sticker     { id, packId, asset, type, emoji, metadata }
```

| Fase | Contenido |
| --- | --- |
| **ST1** | 😊 Emojis Unicode + picker |
| **ST2** | 🧩 Stickers desde galería |
| **ST3** | 📥 Importación de packs |
| **ST4** | ⭐ Favoritos / recientes / packs |
| **ST5** | ✏️ Crear stickers (cámara, galería, archivo, dibujar) |
| **ST6** | 🤖 Creación con IA |

**Decisión congelada (importante):** un sticker **no** debe convertirse en
`MessageContentType.document`. Por debajo será un archivo cifrado, pero a nivel
de experiencia es **tipo de contenido propio** cuando lleguen ST1/ST2: un sticker
debe verse **como sticker**, no como una tarjeta `WEBP · 82 KB · Abrir`.

---

## 4. Decisiones congeladas

1. 🔒 **Ahora (tras FV2) → FV3: PDF.** Inmediatamente después de FV2.
2. 🚫 **No siluetas todavía** (FV9 va después de FV8).
3. ✅ **Lista de conversaciones hecha**: los visores ya existen, así que el preview
   se diseñó una sola vez (`🎤 Mensaje de voz · 🖼️ Foto · 🎬 Vídeo ·
   📄 documento.pdf · 📎 archivo.zip · 📱 APK · 🎵 Audio · 👤 Contacto`).
4. ✅ El contrato de `FileViewer` **no** cambia al añadir streaming/progreso.
5. ✅ El cifrado y el protocolo E2E se mantienen intactos.

### 4.1 Lista de conversaciones — ✅ implementado

- **Preview por tipo** del último mensaje (`lib/ui/components/chat_preview.dart`),
  reutilizando el Sistema Visual de Tipos de Archivo para elegir el icono del
  adjunto: `🎤 Mensaje de voz`, `🖼️ Foto`, `🎬 Vídeo`, `👤 Contacto`,
  `📄 documento.pdf`, `📎 archivo.zip`, `📱 app.apk`, `🎵 cancion.mp3`.
- **Sin colores grandes**: el color queda como acento (hora en color de marca); la
  lista se mantiene tranquila.
- **No leídos**: badge con contador, nombre y última línea en **negrita** cuando hay
  mensajes sin leer; marcar como leído al entrar (ya existía).
- Pendiente por falta de tipo en el protocolo: `📍 Ubicación` (no hay
  `MessageContentType` para ubicación; requeriría abrir protocolo, hoy congelado) y
  `🧩 Sticker` (llega con ST1–ST6).
- Pendiente de decisión (FV6): leer **RAR/7Z** dentro de la app exige una
  dependencia extra (el paquete `archive` no los decodifica). Hoy se avisa y se
  ofrece abrir con el sistema.

---

## 5. Convenciones del proyecto

- Cada cambio de código **sube versión/build** en `pubspec.yaml` y **actualiza
  `CHANGELOG.md`**.
- Tests: `flutter test` debe quedar en verde; los visores se cubren en
  `test/ui/` (`file_viewer_test.dart`, `file_viewers_fv2_test.dart`, …).
- `flutter analyze` limpio.
