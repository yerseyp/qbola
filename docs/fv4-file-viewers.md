# FV4 · Visores de TXT, JSON y código — plan congelado

> **Estado:** **FV4.0–FV4.4 implementados**. Ver §15.
> **Fase:** FV4 del *Qbolá File Experience* (ver `docs/qbola-file-experience.md`).
> **Regla:** este documento **congela decisiones**. Lo que figura como «fuera de
> alcance» **no** se implementa en FV4 aunque parezca una mejora fácil.

---

## 1. Objetivo y alcance

Añadir a Qbolá **visores internos** para:

1. **TXT** — texto plano local, UTF-8, scroll, selección/copia, archivos grandes sin explotar la memoria.
2. **JSON** — `.json`, visualización legible/indentada cuando es válido y pequeño; si es inválido, se muestra como texto.
3. **Código** — `.dart`, `.py`, `.js`, `.ts`, `.html`, `.css`, `.sql`, `.java`, `.kt`, `.c`, `.cpp`, `.h`, etc.; **primero un visor confiable**, el resaltado de sintaxis **no** entra en FV4.

**No** es objetivo de FV4: editar archivos, streaming/paginación por chunks, resaltado de sintaxis, plegado de objetos/arrays, tablas (CSV), ni formatos de Office/comprimidos/APK/SVG (FV5–FV8).

---

## 2. Principios y separación de responsabilidades (congelado)

```text
FileVisual → FileViewerRouter → FileViewer
```

- **`FileViewerArgs.bytes` ya contiene los bytes resueltos**: el contenido
  **descifrado**, ya descargado y en memoria por el propietario de la burbuja
  (`FileMessageBubble`). El visor **solo presenta**.
- **Ningún visor**:
  - inicia **descargas**;
  - accede al **relay**, a Supabase o a la **caché de adjuntos**;
  - conoce **claves** ni descifra nada;
  - realiza **cualquier** operación de red.
- **Sin cambios** en caché, relay, cifrado, descarga, protocolo E2E, Supabase ni TURN.
- El contrato `FileViewer` / `FileViewerRouter` / `FileViewerScope` **no se modifica**.
  El único cambio fuera de `lib/ui/viewer/` es **clasificación visual** en
  `lib/ui/components/file_type_visual.dart` (ver §4 y §5).

---

## 3. Arquitectura

```text
FileViewerRouter (lib/ui/viewer/file_viewer.dart)   ← sin cambios
  ├── ImageViewer / VideoViewer / AudioViewer / PdfViewer   (existentes)
  ├── CodeViewer      (FileVisualFamily.code)               ← FV4
  ├── JsonViewer      (glyph 'JSON' / mime application/json) ← FV4
  ├── TextViewer      (FileVisualFamily.text)               ← FV4
  └── fallback: SystemFileViewer                             (existente)
```

**Lector compartido** (evita triplicar lógica de decodificación/maquetado):

```text
text_reader.dart
  ├── helpers puros (testeables, sin UI)   → decodeText / DecodedText
  └── TextReaderPage (StatefulWidget)      → pantalla completa reutilizable
        ▲
        ├── TextViewer  (texto plano)
        ├── JsonViewer  (texto ya formateado por su helper puro)
        └── CodeViewer  (texto + etiqueta de lenguaje)
```

Registro en `buildQbolaFileViewers()` (`system_file_viewer.dart`), **el orden importa** (gana el primero que declare soportar el tipo):

```dart
viewers: [ImageViewer(), VideoViewer(), AudioViewer(), PdfViewer(),
          CodeViewer(), JsonViewer(), TextViewer()],
fallback: SystemFileViewer(),
```

---

## 4. Decisiones cerradas (aprobadas)

| # | Pregunta | Decisión |
| --- | --- | --- |
| 1 | Umbral de render completo | **1 MiB**; por encima, **vista parcial** (ver §8) |
| 2 | Búsqueda | **Después**: es el sub-paso **FV4.4**, no entra en la v1 de TXT |
| 3 | Cómo distinguir código en `FileVisual` | **Nueva familia `FileVisualFamily.code`** (aditivo) |
| 4 | CSV | **Fuera de FV4** (queda en familia «excel»; ver FV5) |

---

## 5. Extensiones → familia → visor

| Extensiones | Familia (`FileVisualFamily`) | Visor |
| --- | --- | --- |
| `txt`, `log`, `md`, `rtf`, `xml` | `text` | `TextViewer` |
| `json` (+ mime `application/json`) | `text` (glyph `JSON`) | `JsonViewer` |
| `dart`, `py`, `js`, `ts`, `jsx`, `tsx`, `html`, `css`, `sql`, `java`, `kt`, `c`, `h`, `cpp`, `hpp`, `cs`, `go`, `rs`, `php`, `rb`, `sh`, `yaml`, `yml`, `toml`, `ini`, `gradle`, `swift`, `lua`, `pl`, `r` | `code` | `CodeViewer` |
| `csv` | «excel» (sin cambios) | **Sistema / FV5** — fuera de FV4 |
| todo lo demás | sin cambios | sin cambios (imagen/vídeo/audio/PDF/sistema) |

Notas:
- `FileVisualFamily.code` es un valor **nuevo y aditivo** del enum; los usos
  existentes deben revisarse para mantener `switch` exhaustivos.
- El **glifo** sigue siendo la extensión en mayúsculas (≤4 car.), color de
  familia `text` (pizarra). El color/glifo **no** son contrato de protocolo.
- Un archivo sin extensión reconocible sigue cayendo en `generic` → Sistema.

---

## 6. Contrato de `text_reader.dart`

`lib/ui/viewer/text_reader.dart` expone **helpers puros** (sin `BuildContext`, testeables) y **una** página reutilizable.

### 6.1 Helpers puros

```dart
/// Resultado de decodificar bytes para mostrar.
final class DecodedText {
  final String text;        // texto listo para mostrar (puede estar truncado)
  final bool binary;        // true → no es texto legible (ver §7)
  final bool truncated;     // true → se aplicó la vista parcial (§8)
  final int totalBytes;     // tamaño original
  final int lineCount;      // líneas del texto mostrado
  final String? note;       // aviso a mostrar al usuario (p. ej. "vista parcial")
}

/// Decodifica [bytes] como UTF-8 (strip BOM, allowMalformed) aplicando límites.
DecodedText decodeText(Uint8List bytes);

/// `true` si los bytes no parecen texto legible (NUL / alta proporción de
/// bytes no imprimibles). Barato: muestrea el inicio y calcula proporción.
bool looksBinary(Uint8List bytes);
```

### 6.2 Página reutilizable

```dart
class TextReaderPage extends StatefulWidget {
  const TextReaderPage({
    required this.name,          // nombre del archivo (encabezado)
    required this.decoded,       // DecodedText ya calculado por el visor
    this.languageLabel,          // p. ej. 'Dart' (solo CodeViewer); null si N/A
    this.showLineNumbers = true, // gutter de números de línea
    this.initialWrap = true,     // wrap inicial (ver §9)
    this.onOpenWithSystem,       // acción "Abrir con el sistema" (modo binario)
  });
}
```

Responsabilidades de `TextReaderPage`:

- Barra superior: **nombre**, tamaño (`totalBytes`), `languageLabel` (si aplica), toggle **wrap**, toggle **tema claro/oscuro**, **copiar**, **compartir**, cerrar.
- Barra inferior / aviso: `note` cuando `truncated` (vista parcial) o `binary`.
- Cuerpo: ver §8 (virtualizado).
- **No** decodifica ni descarga: recibe `DecodedText` ya resuelto. Así `JsonViewer`/`CodeViewer` comparten la misma pantalla.

> Los tres visores (`TextViewer`, `JsonViewer`, `CodeViewer`) son **envoltorios
> finos**: calculan su `DecodedText` (y, en JSON, el formateo) y abren `TextReaderPage`.

### 6.3 Archivos

```text
lib/ui/viewer/
  text_reader.dart   → decodeText / looksBinary / TextReaderPage / constantes (§8)
  text_viewer.dart   → TextViewer implements FileViewer   (family: text, no JSON)
  json_viewer.dart   → JsonViewer implements FileViewer   + formatJsonForDisplay()
  code_viewer.dart   → CodeViewer implements FileViewer   + languageLabelFor()
```

- `JsonViewer`: `formatJsonForDisplay(Uint8List) → String?` puro (ver §7).
- `CodeViewer`: `languageLabelFor(String fileName) → String?` puro (ext→nombre),
  **sin** resaltado.

---

## 7. Detección y decodificación (congelado)

- **Codificación:** **UTF-8** con `allowMalformed: true`.
- **BOM UTF-8** (`EF BB BF`): se **descarta** antes de mostrar.
- **Binario:** si `looksBinary(bytes)` (hay NUL o alta proporción de bytes no
  imprimibles) → **no** se vuelca basura. `DecodedText.binary = true`; la página
  muestra un aviso y la acción **«Abrir con el sistema»** (fallback
  `SystemFileViewer`).
- **JSON** (`JsonViewer`):
  - `jsonDecode` → si es **válido** y el texto ≤ `kJsonPrettyMaxBytes` (§8):
    se formatea con `JsonEncoder.withIndent('  ')` y se muestra indentado.
  - Si es **inválido** (p. ej. `.jsonc` con comentarios, JSON a medias) → **se
    muestra como texto** sin romper (mismo `TextReaderPage`).
  - Si es válido pero **grande** (> umbral de pretty) → se muestra **sin**
    formatear (evita inflar).
- **Lenguaje (código):** `languageLabelFor` es un mapeo **puro** `ext → nombre`
  para la etiqueta del encabezado. **No** hay resaltado en FV4.

---

## 8. Límites y memoria (congelado)

Constantes **locales de FV4** (en `text_reader.dart`; **no** son constantes de
protocolo; ajustables sin tocar el relay):

| Constante | Valor | Significado |
| --- | --- | --- |
| `kTextFullRenderMaxBytes` | **1 MiB** | hasta aquí, render completo (todas las líneas) |
| `kTextPartialMaxLines` | **20 000** | tope de líneas en vista parcial |
| `kTextPartialMaxBytes` | **2 MiB** | tope de texto en vista parcial |
| `kJsonPrettyMaxBytes` | **256 KB** | solo se indenta si el JSON no supera esto |

Comportamiento:
- **≤ 1 MiB:** texto completo; números de línea; (búsqueda a partir de FV4.4).
- **> 1 MiB:** **vista parcial** → primeras `kTextPartialMaxLines` líneas o
  `kTextPartialMaxBytes` (lo que ocurra primero) + `note` «archivo grande: vista
  parcial»; **sin** búsqueda global.
- **Techo de la infraestructura:** `kMaxAttachmentBytes` (~50 MiB,
  `lib/domain/models/file_attachment.dart`). FV4 **nunca** maqueta eso como
  texto: cae siempre en vista parcial.
- **Maquetado virtualizado:** `ListView.builder` **por línea** con gutter de
  números (no se construye un `Text` gigante). Para textos pequeños se puede
  usar selección sobre el propio listado.

---

## 9. Wrap (congelado)

| Contenido | Wrap inicial |
| --- | --- |
| TXT | **ON** |
| JSON | **ON** |
| Código | **OFF** (scroll horizontal) |

El usuario puede alternarlo en la barra superior (toggle **no persistido**).

---

## 10. Tema (congelado)

- Fondo y colores **siguen el tema** de la app.
- **Toggle claro/oscuro** en la barra superior, **solo en la sesión del visor**
  (**no** se persiste; no se toca el almacén de ajustes).
- Tipografía **monoespaciada del sistema** (`fontFamily: 'monospace'` con
  fallback). **Sin** fuentes nuevas ni assets.
- **Implementación:** `TextReaderPage` trae su propia paleta clara/oscura y la
  elige según el *brightness* de la app, con anulación de sesión (`_darkOverride`).

---

## 11. Copiar / compartir (congelado)

- **Copiar**: copia el texto mostrado (o la selección). En vista parcial avisa
  que **no** es el archivo completo.
- **Compartir**: reutiliza el mecanismo existente (el mismo que usan otros
  visores, p. ej. `ImageViewer`); comparte el **archivo**.

---

## 12. Búsqueda (solo FV4.4)

- **Implementado** en `TextReaderPage`: botón **Buscar** en la barra superior que
  abre un campo de búsqueda; contador **«N de M»**; botones **Anterior** /
  **Siguiente** con recorrido **circular**; **resaltado** de coincidencias (la
  seleccionada con color propio); **desplazamiento automático** hacia la
  coincidencia; **cerrar** devuelve el visor a su estado normal sin alterar el
  documento.
- La comparación **no distingue mayúsculas**.
- Opera **solo sobre el texto ya cargado** (`_lines`): en vista parcial (> 1 MiB)
  busca únicamente en la ventana parcial, nunca en lo no cargado.

---

## 13. Fuera de alcance (explícito — no implementar en FV4)

- **CSV** (familia «excel») → FV5.
- **Resaltado de sintaxis** y **plegado** de objetos/arrays → después de FV4.
- **Edición** de archivos.
- **Streaming / paginación por chunks** y apertura por `RandomAccessFile`.
- **Formatos de Office**, **archivos comprimidos**, **APK**, **SVG** → FV5–FV8.
- **Persistencia** de preferencias del visor (tema/wrap).
- **Detección de codificación** más allá de UTF-8 (Latin-1/UTF-16) — no entra; si
  el texto sale malformado, se muestra con `allowMalformed`.
- **Cualquier** cambio en caché, relay, E2E, descarga, protocolo, Supabase o TURN.

---

## 14. Sin cambios en (recordatorio de seguridad)

> **FileViewerArgs.bytes ya contiene los bytes resueltos.** Ningún visor inicia
> descargas ni accede directamente al relay/caché. FV4 **no** modifica caché,
> relay, E2E, descarga, protocolo, Supabase ni TURN.

---

## 15. Orden de implementación

| Sub-paso | Contenido | Entregable |
| --- | --- | --- |
| **FV4.0** | Clasificación visual de código | `FileVisualFamily.code` + extensiones en `file_type_visual.dart`; actualizar `file_type_visual_test.dart` ✅ |
| **FV4.1** | Lector + texto plano | `text_reader.dart` (`decodeText`, `looksBinary`, `TextReaderPage`, constantes) + `text_viewer.dart`; registrar en el router ✅ |
| **FV4.2** | JSON | `json_viewer.dart` (`formatJsonForDisplay`) + registro ✅ |
| **FV4.3** | Código | `code_viewer.dart` (`languageLabelFor`) + registro ✅ |
| **FV4.4** | Búsqueda | Campo + «N de M» + prev/next circular + resaltado + auto-scroll en `TextReaderPage` ✅ |

> **Estado (2026-10-08):** FV4.0–FV4.4 implementados en `lib/ui/viewer/` y
> registrados en `buildQbolaFileViewers()`
> (`CodeViewer → JsonViewer → TextViewer`, antes del fallback de sistema).
> Tests: `test/ui/file_viewers_fv4_test.dart`, `test/ui/file_type_visual_test.dart`
> y `test/ui/file_viewers_fv4_4_test.dart` (búsqueda, 8 casos; verdes).
> **Cerrado:** `flutter analyze` sin issues y suite completa verde; cumple la
> condición de cierre de §17.

---

## 16. Criterios de aceptación y tests

Archivo de pruebas: `test/ui/file_viewers_fv4_test.dart` (+ actualización de
`test/ui/file_type_visual_test.dart`). **Ambos existen y pasan** (FV4.0–FV4.3).

Debe cubrir, como mínimo:

- **Enrutado** (`supports()` de cada visor y **orden** del router):
  - `.txt/.log/.md/.xml` → `TextViewer` (no Sistema).
  - `.json` → `JsonViewer`.
  - `.dart/.py/.js/…` → `CodeViewer`.
  - `.csv` → **Sistema** (fuera de FV4).
- **Decodificación**: UTF-8 normal; UTF-8 con **BOM** (se descarta); UTF-8
  **malformado** no rompe (`allowMalformed`).
- **Binario** (`looksBinary`) → `binary = true` (aviso + «Abrir con el sistema»).
- **Límites**: ≤ 1 MiB → completo (`truncated = false`); > 1 MiB → **vista
  parcial** (`truncated = true`, respeta `kTextPartialMaxLines`/`kTextPartialMaxBytes`).
- **JSON**: válido y pequeño → **indentado**; inválido → **texto**; válido y
  grande → **sin** indentar.
- **Wrap**: inicial TXT/JSON **ON**, código **OFF**.
- **Copia**: disponible; en vista parcial el aviso indica que es parcial.
- **Sin red**: el visor no hace llamadas (no hay dependencia de red en FV4).

---

## 17. Condición de cierre

FV4 se considera cerrado cuando:

- `flutter analyze` → **sin issues**;
- **suite completa verde** (incluyendo los tests existentes de FV1–FV3);
- no hay cambios fuera de `lib/ui/viewer/`, `lib/ui/components/file_type_visual.dart`
  y los tests correspondientes;
- se actualiza `CHANGELOG.md` y la `version:` de `pubspec.yaml` (convención del repo).
