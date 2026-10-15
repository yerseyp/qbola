# FV5 · Visores de Office (DOCX / XLSX / PPTX) — plan congelado

> **Estado:** **FV5.0–FV5.3 implementados** (§12). FV5 cerrado.
> **Fase:** FV5 del *Qbolá File Experience* (ver `docs/qbola-file-experience.md`).
> **Regla:** este documento **congela decisiones**. Lo que figure como «fuera de
> alcance» **no** se implementa en FV5 aunque parezca una mejora fácil.

---

## 1. Objetivo y alcance

Añadir a Qbolá **visores internos de solo lectura** para los formatos de Office:

1. **DOCX** — párrafos, encabezados, negrita/cursiva/subrayado, listas, tablas e
   imágenes embebidas.
2. **XLSX** (+ **CSV**) — cuadrícula por hojas, con valores de celda; scroll y
   zoom; sin fórmulas recalculadas.
3. **PPTX** — diapositivas paginadas: texto por forma + imágenes embebidas.

**No** es objetivo de FV5: editar, guardar, exportar, fidelidad *pixel-perfect*,
macros, gráficos, animaciones, ecuaciones (OMML), notas al pie, comentarios,
paginación de impresión, ni formatos binarios antiguos (`.doc`, `.xls`, `.ppt`).

---

## 2. Principios y separación de responsabilidades (congelado)

Igual que FV1–FV4:

```text
FileVisual → FileViewerRouter → FileViewer
```

- **`FileViewerArgs.bytes` ya contiene los bytes resueltos** (descifrados y en
  memoria por la burbuja). El visor **solo presenta**.
- **Ningún visor**: descarga, toca el relay/Supabase, conoce claves, ni hace
  **ninguna** operación de red.
- **Sin cambios** en caché, relay, cifrado, descarga, protocolo E2E, Supabase ni
  TURN. El contrato `FileViewer` / `FileViewerRouter` / `FileViewerScope` **no se
  modifica**.
- **Parsers puros y testeables** (sin `BuildContext`) separados de la
  presentación, como en `text_reader.dart` (FV4).
- **Parseo fuera del hilo de UI** (`Isolate.run`/`compute`): los parsers son
  funciones puras sobre `Uint8List`, aptas para isolate. (Alineado con el
  mandato de *app rápida*.)

---

## 3. Decisión de motor (la decisión crítica)

Contexto: el roadmap dice *«no escribir un motor propio; estudiar un visor
compatible»*. La investigación de paquetes actuales (2026) deja este panorama
para **offline, liviano y sin WebView**:

| Paquete | Cobertura | Problema para Qbolá |
| --- | --- | --- |
| `docx_viewer_plus` | DOCX (ver+**editar**) | Usa **WebView** y edición; muy nuevo; nos sobra casi todo. |
| `universal_dockit` | 15 formatos | **Beta**, SDK nativo por JitPack, dependencia pesada. |
| `neo_office` | DOCX/PPTX/XLSX | Motor **Rust**; **Android «Planned»** (no sirve hoy). |
| `microsoft_viewer` | DOCX/PPTX/XLSX | Convierte a HTML (`flutter_widget_from_html`); publicador no verificado. |
| `sheetifye` | XLSX/CSV | Añade **Riverpod** y es editor; dependencia grande. |
| `excel` / `excel_plus` | XLSX/CSV (no-UI) | Solo lectura de datos; útil, pero puede forzar subida de `archive`/`xml`. |
| `dart_pptx` / `flutter_pptx` | PPTX | Solo **crean**; no leen. |

**Conclusión:** no existe un visor único que cubra DOCX+XLSX+PPTX de forma
offline, liviana y sin WebView/SDK nativo. Por tanto:

> **Decisión confirmada (2026-10-08):** parsers mínimos propios de solo lectura
> sobre `archive` + `xml`, con presentación en widgets Flutter nativos.
> `archive` y `xml` **ya están resueltos** en `pubspec.lock` (transitivas): no
> añaden peso binario ni grafo nuevo. XLSX/CSV también con parser propio (§12).

Esto **se desvía** del consejo del roadmap («no escribir un motor propio»), y es
deliberado: las alternativas existentes imponen WebView, SDK nativo, Rust sin
Android o dependencias pesadas, todo en contra del mandato **rápida / sin datos /
offline**. Lo que se escribe es un **extractor acotado y de solo lectura**, no un
motor de render fiel.

---

## 4. Arquitectura

```text
FileViewerRouter (lib/ui/viewer/file_viewer.dart)      ← sin cambios
  ├── … visores existentes (Image/Video/Audio/Pdf/Code/Json/Text)
  ├── DocxViewer   (glyph DOC/DOCX/ODT → familia office)  ← FV5.1
  ├── SheetViewer  (glyph XLS/XLSX/CSV/ODS)               ← FV5.2
  ├── PptxViewer   (glyph PPT/PPTX/ODP)                   ← FV5.3
  └── fallback: SystemFileViewer
```

Registro en `buildQbolaFileViewers()` (`system_file_viewer.dart`), **antes** de
`TextViewer` y del fallback. Cada visor declara `supports(visual)` por
**familia/glifo** (nunca por red ni por contenido).

```text
lib/ui/viewer/
  docx_reader.dart   → parseDocx / DocxDocument / DocxBlock   + DocxReaderPage
  docx_viewer.dart   → DocxViewer implements FileViewer
  sheet_reader.dart  → parseWorkbook / SheetWorkbook / SheetData + SheetPage
  sheet_viewer.dart  → SheetViewer implements FileViewer
  pptx_reader.dart   → parsePptx / PptxDeck / PptxSlide       + PptxPage
  pptx_viewer.dart   → PptxViewer implements FileViewer
```

---

## 5. Clasificación visual (decisión)

Hoy DOC/DOCX/ODT, XLS/XLSX/CSV/ODS y PPT/PPTX/ODP caen en
`FileVisualFamily.document` con su **color de formato** (Word azul, Excel verde,
PowerPoint naranja) y glifo de extensión (`file_type_visual.dart`).

- **Opción A (confirmada):** añadir `FileVisualFamily.office` (valor **aditivo**,
  como se hizo con `code` en FV4). Los tres formatos pasan a `office`, **sin
  cambiar** su color ni su glifo. Los visores distinguen Word/Excel/PPT por el
  **glifo**. Los `switch` existentes sobre `FileVisualFamily` se revisan para
  seguir exhaustivos.
- **Opción B:** dejar la familia como `document` y enrutar solo por **glifo**.
  Menos limpio, cero riesgo de romper `switch` existentes.

Recomiendo **A** por coherencia con FV4; se confirma al aprobar el plan.

---

## 6. Contratos de los parsers (puros)

```dart
// docx_reader.dart
sealed class DocxBlock {}
final class DocxHeading   extends DocxBlock { final int level; final String text; }
final class DocxParagraph extends DocxBlock { final List<DocxRun> runs; }
final class DocxRun       { final String text; final bool bold, italic, underline; }
final class DocxList      extends DocxBlock { final bool ordered; final List<String> items; }
final class DocxTable     extends DocxBlock { final List<List<String>> rows; }
final class DocxImage     extends DocxBlock { final Uint8List bytes; final String? alt; }
final class DocxDocument  { final List<DocxBlock> blocks; final bool truncated; }

/// `null` si no es un DOCX válido (→ el visor hace fallback al sistema).
DocxDocument? parseDocx(Uint8List bytes, {DocxLimits limits});
```

```dart
// sheet_reader.dart
final class SheetData {
  final String name;
  final List<List<String>> rows;
  final int maxRows, maxCols;
  final bool truncated;
}
final class SheetWorkbook { final List<SheetData> sheets; final bool truncated; }

SheetWorkbook? parseWorkbook(Uint8List bytes, {required String fileName, SheetLimits limits});
```

```dart
// pptx_reader.dart
final class PptxSlide { final List<String> texts; final List<Uint8List> images; }
final class PptxDeck  { final List<PptxSlide> slides; final bool truncated; }

PptxDeck? parsePptx(Uint8List bytes, {PptxLimits limits});
```

Todos: **puros**, sin `BuildContext`, sin red, con **límites** (§7) aplicados
dentro del parser (para poder cortar antes de materializar memoria).

---

## 7. Límites y memoria (congelado)

Constantes **locales de FV5** (NO son de protocolo). El techo de la
infraestructura sigue siendo `kMaxAttachmentBytes` (~50 MiB): FV5 **nunca** debe
intentar maquetar eso entero.

| Constante | Valor propuesto | Significado |
| --- | --- | --- |
| `kOfficeMaxSourceBytes` | **16 MiB** | por encima, no se parsea: aviso + «Abrir con el sistema» |
| `kDocxMaxBlocks` | **20 000** | tope de bloques (párrafos/listas/tablas) |
| `kDocxInlineImageMaxBytes` | **4 MiB** | imágenes mayores no se decodifican (se listan como «imagen») |
| `kSheetMaxRows` / `kSheetMaxCols` | **5 000** / **256** | tope por hoja mostrada |
| `kSheetMaxCells` | **200 000** | corta hojas enormes antes de materializar |
| `kPptxMaxSlides` | **300** | tope de diapositivas |
| `kPptxSlideImageMaxBytes` | **8 MiB** | por imagen embebida |

Reglas:
- **Parseo en isolate**; el resultado se transfiere a la UI ya acotado.
- **Vista parcial** con aviso cuando se corta (mismo lenguaje que FV4 §8).
- **Formato no reconocido o corrupto** → `parse*` devuelve `null` → el visor
  delega en `SystemFileViewer` (comportamiento histórico intacto).

---

## 8. Presentación / fidelidad (congelado)

- FV5 es **lectura legible**, no *pixel-perfect*:
  - DOCX: flujo vertical de bloques con tipografía del tema; tablas como
    cuadrícula simple; imágenes inline escaladas al ancho.
  - XLSX/CSV: `SheetPage` con **cuadrícula virtualizada** (fila×columna),
    cabecera de letras/números, selector de hoja, scroll 2D; sin edición.
  - PPTX: **paginado** (una diapositiva por página) con swipe; texto e imágenes.
- Reutiliza lo existente donde aplique (`text_reader.dart` para texto de PPTX,
  `viewer_temp_file.dart` para compartir).

---

## 9. Tema / copiar / compartir (congelado)

- Colores **según el tema** de la app; **toggle claro/oscuro** de sesión (mismo
  patrón que `TextReaderPage`, sin persistir).
- **Copiar**: texto del bloque/diapositiva/celda seleccionada.
- **Compartir**: el **archivo**, con el mecanismo existente.

---

## 10. Fuera de alcance (explícito — no implementar en FV5)

- **Edición/guardado/exportación** de cualquier formato.
- **Fidelidad pixel-perfect**, fuentes embebidas, saltos de página, impresión.
- **Fórmulas** recalculadas, **gráficos**, tablas dinámicas, formato condicional.
- **Animaciones/transiciones** y notas del orador de PPTX.
- **Ecuaciones (OMML)**, notas al pie, comentarios, control de cambios.
- **Formatos binarios antiguos** (`.doc`, `.xls`, `.ppt`) y **OpenDocument**
  (`.odt/.ods/.odp`) → de momento **sistema** (se evalúa más adelante).
- **Office cifrado con contraseña / DRM**.
- **Cualquier** cambio en caché, relay, E2E, descarga, protocolo, Supabase o TURN.

---

## 11. Sin cambios en (recordatorio de seguridad)

> **`FileViewerArgs.bytes` ya contiene los bytes resueltos.** Ningún visor inicia
> descargas ni accede al relay/caché. FV5 **no** modifica caché, relay, E2E,
> descarga, protocolo, Supabase ni TURN.

---

## 12. Orden de implementación

| Sub-paso | Contenido | Entregable |
| --- | --- | --- |
| **FV5.0** | Clasificación visual | `FileVisualFamily.office` (§5, aditivo) + extensiones; actualizar `file_type_visual_test.dart`. **No** se registra ningún visor todavía (evita que abran una pantalla vacía antes de tener parser) ✅ |
| **FV5.1** | DOCX | `docx_reader.dart` (parser puro + límites) + `DocxReaderPage` + `DocxViewer` ✅ |
| **FV5.2** | XLSX / CSV | `sheet_reader.dart` (parser propio sobre archive+xml) + `SheetPage` (cuadrícula virtualizada) + `SheetViewer` ✅ |
| **FV5.3** | PPTX | `pptx_reader.dart` + `PptxPage` (paginado) + `PptxViewer` ✅ |

Cada sub-paso: **tests verdes + `flutter analyze` limpio** antes de seguir.

---

## 13. Criterios de aceptación y tests

En `test/ui/` (nuevos: `file_viewers_fv5_test.dart`, y `*_reader_test.dart` puros):

- **Enrutado**: `.docx/.xlsx/.csv/.pptx` → visor interno; `.odt/.ods/.odp` y
  binarios antiguos → **sistema**; orden del router correcto.
- **Parsers puros** (fixtures pequeñas en `test/`): DOCX (encabezados, runs con
  formato, listas, tabla, imagen), XLSX (varias hojas, tipos de celda), CSV,
  PPTX (texto e imágenes por diapositiva).
- **Límites** (§7): por encima del tope → vista parcial con aviso; nunca se
  superan las constantes.
- **Formato inválido/corrupto** → `null` → fallback al sistema.
- **Sin red**: los visores no dependen de red.
- **UI**: DOCX renderiza bloques; XLSX virtualiza (no construye todas las celdas
  de golpe); PPTX pagina.

---

## 14. Condición de cierre

FV5 se considera cerrado cuando:

- `flutter analyze` → **sin issues**;
- **suite completa verde** (incluyendo FV1–FV4);
- no hay cambios fuera de `lib/ui/viewer/`, `lib/ui/components/file_type_visual.dart`,
  `pubspec.yaml` y los tests correspondientes;
- se actualiza `CHANGELOG.md` y la `version:` de `pubspec.yaml` (convención del repo).
