# Qbolá Descargas (carpeta pública y Multimedia)

Estado: **implementado**. Los archivos que el usuario descarga desde Qbolá se
guardan en una carpeta **visible** del teléfono, y la pestaña **Multimedia** de
cada conversación los muestra agrupados por tipo.

> No toca protocolo, cifrado ni transporte: el archivo se descifra en el
> dispositivo (como hasta ahora) y solo cambia **dónde se guarda** y **cómo se
> navega**.

## 1. Carpeta «Qbola Descargas»

Servicio `lib/infra/storage/qbola_downloads.dart`. Raíz por plataforma:

| Plataforma | Raíz |
| --- | --- |
| Android | `/storage/emulated/0/Qbola Descargas/` |
| iOS | `<documentos de la app>/Qbola Descargas/` (no hay carpeta pública) |
| Escritorio | `<Descargas del usuario>/Qbola Descargas/` |

Subcarpetas (una por tipo), definidas en `lib/domain/models/media_category.dart`:

| Categoría | Carpeta |
| --- | --- |
| Fotos | `fotos/` |
| Vídeos | `videos/` |
| Audio | `audio/` |
| Documentos | `documentos/` |
| Apps | `apps/` |

- **Nombres**: se sanean (sin `\ / : * ? " < > |` ni control) y **no se
  sobrescribe**: si el nombre existe, se añade ` (1)`, ` (2)`…
- **Privacidad**: son archivos que el usuario decide descargar a su
  almacenamiento, así que van **en claro** (la caché interna sigue cifrada).

## 2. Permiso «Acceso a todos los archivos»

En Android 11+ (API 30) escribir en la **raíz** del almacenamiento exige
`MANAGE_EXTERNAL_STORAGE`:

- **Manifiesto**: `android.permission.MANAGE_EXTERNAL_STORAGE` y
  `android:requestLegacyExternalStorage="true"` (para Android 10).
- **Puente nativo** `com.qbola/platform` (`PlatformBridgeHandler.kt`):
  - `hasAllFilesAccess()` — `Environment.isExternalStorageManager()` en API 30+;
    `WRITE_EXTERNAL_STORAGE` en versiones anteriores.
  - `requestAllFilesAccess()` — abre `ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION`
    (con respaldo a la pantalla general).
- **Contrato Dart**: `PlatformBridge.hasAllFilesAccess` / `requestAllFilesAccess`.

La app pide el permiso **la primera vez** que el usuario intenta guardar un
archivo; si aún no está concedido, abre los ajustes y pide reintentar.

> **Nota de distribución**: `MANAGE_EXTERNAL_STORAGE` es un permiso restringido
> por Google Play (pensado para gestores de archivos y antivirus). Para
> instalación **directa por APK** no hay problema; si Qbolá se publicara en Play,
> habría que justificar el uso o adoptar `Download/Qbola Descargas` con MediaStore.

## 3. Multimedia de una conversación

`lib/ui/chat/chat_media_screen.dart`:

1. Al abrirse carga el **historial completo** de la conversación
   (`ensureHistoryLoaded`).
2. Muestra las **subcarpetas por tipo** con su recuento; las vacías quedan
   desactivadas.
3. Al entrar en una carpeta, lista los archivos (nombre, tamaño, fecha y
   sentido Enviado/Recibido).
4. Al tocar un archivo: se **descarga**, se **guarda** en `Qbola Descargas/<tipo>/`
   (y se añade a la **galería** si es foto o vídeo) y se **abre** con el visor
   interno (`FileViewerRouter`).

La clasificación vive en `lib/ui/media/media_catalog.dart` (puro):

- Imagen → `fotos`; vídeo → `videos`; audio (nota de voz) → `audio`.
- Documento → según la **extensión** (reutiliza `resolveFileVisual`):
  audio/vídeo/imagen/app (`apk`) van a su carpeta; el resto a `documentos`.
- Se excluyen los mensajes de control y las **fotos de perfil**
  (`qbola-avatar.jpg`).

### Alcance
- Muestra lo **compartido en la conversación** (enviado y recibido).
- `mimeTypeForFile` (en `file_type_visual.dart`) centraliza el MIME por
  extensión; el chat lo reutiliza.

## 4. Verificación

- `flutter analyze` → sin issues.
- Suite completa → **696 verdes** (12 nuevos: clasificación/agrupación y servicio
  de descargas).
