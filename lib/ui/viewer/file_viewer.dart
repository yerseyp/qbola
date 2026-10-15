// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

/// **Qbolá File Viewer — Fundación (FV1).**
///
/// Punto de extensión para mostrar archivos **dentro** de Qbolá. La decisión de
/// qué visor usar se toma a partir de [FileVisual] (ya resuelto por
/// MIME/extensión en `file_type_visual.dart`). Nada de esto toca el protocolo
/// E2E, el cifrado ni el almacenamiento: el visor recibe los **bytes ya
/// descifrados** y nunca conoce claves ni habla con Supabase.
///
/// FV1 define el contrato y el enrutado; los visores concretos (imagen, vídeo,
/// audio, PDF, texto, Office, comprimidos, APK, SVG) llegan en fases siguientes.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:qbola/ui/components/file_type_visual.dart';

/// Datos que un visor necesita para presentar un archivo.
///
/// [bytes] son el contenido **descifrado** ya disponible localmente. En FV1 el
/// propietario de la burbuja ya descargó/descifró el archivo (y gestiona su
/// estado de progreso); el visor solo lo presenta.
final class FileViewerArgs {
  const FileViewerArgs({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.visual,
    required this.bytes,
  });

  /// Nombre del archivo (con extensión).
  final String name;

  /// Tipo MIME declarado.
  final String mimeType;

  /// Tamaño en claro (bytes).
  final int sizeBytes;

  /// Especificación visual (familia, color, glifo) del archivo.
  final FileVisual visual;

  /// Contenido descifrado, listo para mostrar.
  final Uint8List bytes;
}

/// Contrato de un visor de archivos dentro de Qbolá.
abstract class FileViewer {
  /// `true` si este visor sabe presentar [visual].
  bool supports(FileVisual visual);

  /// Abre el visor. Puede empujar una pantalla o mostrar un diálogo.
  Future<void> open(BuildContext context, FileViewerArgs args);
}

/// Enruta un archivo al visor adecuado.
///
/// Recorre [viewers] en orden y usa el primero que declare soportar el tipo. Si
/// ninguno aplica, delega en [fallback] (por defecto, abrir con el sistema).
final class FileViewerRouter {
  const FileViewerRouter({required List<FileViewer> viewers, required this.fallback})
    : _viewers = viewers;

  final List<FileViewer> _viewers;

  /// Visor de último recurso (nunca `null`).
  final FileViewer fallback;

  /// `true` si hay al menos un visor interno que maneje [visual].
  bool hasInternalViewer(FileVisual visual) =>
      _viewers.any((FileViewer v) => v.supports(visual));

  /// Abre [args] con el visor interno que corresponda, o con [fallback].
  Future<void> open(BuildContext context, FileViewerArgs args) {
    for (final FileViewer viewer in _viewers) {
      if (viewer.supports(args.visual)) {
        return viewer.open(context, args);
      }
    }
    return fallback.open(context, args);
  }
}

/// Publica el [FileViewerRouter] al árbol para que cualquier burbuja pueda
/// abrir archivos sin conocer los visores concretos.
class FileViewerScope extends InheritedWidget {
  const FileViewerScope({super.key, required this.router, required super.child});

  final FileViewerRouter router;

  /// Router activo, o `null` si no hay scope (p. ej. en tests aislados).
  ///
  /// Usa `getInheritedWidgetOfExactType` (sin crear dependencia): se llama desde
  /// callbacks de toque, no desde `build`.
  static FileViewerRouter? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FileViewerScope>()?.router;

  @override
  bool updateShouldNotify(FileViewerScope oldWidget) =>
      oldWidget.router != router;
}
